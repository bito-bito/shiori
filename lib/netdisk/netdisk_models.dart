enum NetdiskProvider { baidu, quark }

extension NetdiskProviderInfo on NetdiskProvider {
  String get label => switch (this) {
        NetdiskProvider.baidu => '百度网盘',
        NetdiskProvider.quark => '夸克网盘',
      };

  String get key => name;

  static NetdiskProvider? fromKey(String? value) {
    for (final p in NetdiskProvider.values) {
      if (p.name == value) return p;
    }
    return null;
  }
}

/// 一个网盘分享链接（已解析出 provider、分享 ID 和提取码）。
class NetdiskLink {
  const NetdiskLink({
    required this.provider,
    required this.shareId,
    this.passcode = '',
    this.uri,
  });

  final NetdiskProvider provider;

  /// 百度：s/ 后面的短链 ID；夸克：s/ 后面的 pwd_id。
  final String shareId;
  final String passcode;
  final Uri? uri;

  String get cacheKey => '$provider::$shareId';
}

class NetdiskShare {
  const NetdiskShare({
    required this.provider,
    required this.title,
    required this.shortId,
    this.stoken,
    this.baiduShareId,
    this.baiduUk,
    this.baiduSekey,
  });

  final NetdiskProvider provider;
  final String title;
  final String shortId;
  final String? stoken;
  final String? baiduShareId;
  final String? baiduUk;
  final String? baiduSekey;
}

/// 网盘分享里的一个文件或目录。
///
/// 文件带足够的信息，离开扫描结果后仍可独立取直链：
/// 夸克需要 fid + share_fid_token + pwd_id + stoken；
/// 百度需要 fs_id + share 短链/短 ID/uk/sekey，下载时由服务端临时转存后取链。
class NetdiskFile {
  const NetdiskFile({
    required this.provider,
    required this.id,
    required this.name,
    this.size = 0,
    this.isDir = false,
    this.token,
    this.path,
    this.folder = '',
    this.shareId,
    this.stoken,
    this.baiduShareId,
    this.baiduUk,
    this.baiduSekey,
  });

  final NetdiskProvider provider;
  final String id;
  final String name;
  final int size;
  final bool isDir;

  /// 夸克的 share_fid_token；百度目录/文件不需要单独 token。
  final String? token;

  /// 百度分享内的绝对路径（下载和目录列表使用）；夸克只用于展示。
  final String? path;

  /// 显示用的文件夹路径（例如 "叹息的亡灵想隐退 / epub"）。
  final String folder;

  final String? shareId;
  final String? stoken;
  final String? baiduShareId;
  final String? baiduUk;
  final String? baiduSekey;

  String get key => '${provider.name}\u001f$id';

  String get lowerName => name.toLowerCase();

  bool get isTxt => lowerName.endsWith('.txt');

  bool get isEpub => lowerName.endsWith('.epub');

  /// 网盘里常见的“txt.zip”单文件压缩章节包，导入时自动解压出 TXT。
  bool get isTxtZip => lowerName.endsWith('.txt.zip');

  bool get isBookFile => !isDir && (isTxt || isEpub || isTxtZip);

  String get formatLabel => isEpub
      ? 'EPUB'
      : isTxtZip
          ? 'TXT 压缩包'
          : 'TXT';

  bool get isReadableBook {
    if (!isBookFile) return false;
    // 少于 512 字节的 TXT（及压缩 TXT）一般是分享说明/备份链接，不是书。
    if ((isTxt || isTxtZip) && size > 0 && size < 512) return false;
    return true;
  }
}

/// 一次扫描的结果。
class NetdiskScanResult {
  const NetdiskScanResult({
    required this.provider,
    required this.title,
    required this.files,
    this.ignored = 0,
    this.foldersVisited = 0,
    this.truncated = false,
  });

  final NetdiskProvider provider;
  final String title;
  final List<NetdiskFile> files;
  final int ignored;
  final int foldersVisited;
  final bool truncated;
}

class NetdiskDownload {
  const NetdiskDownload({
    required this.url,
    required this.headers,
    this.createdPath,
    this.createdFsId,
    this.updatedCookie,
  });

  final Uri url;
  final Map<String, String> headers;

  /// 百度为下载直链而临时转存的文件；下载结束后调用方应清理。
  final String? createdPath;
  final String? createdFsId;

  /// 取链响应 Set-Cookie 更新后的 Cookie，写回账号存储以保持会话新鲜。
  final String? updatedCookie;
}

class NetdiskImportException implements Exception {
  const NetdiskImportException(
    this.message, {
    this.loginRequired = false,
    this.passwordRequired = false,
  });

  final String message;
  final bool loginRequired;
  final bool passwordRequired;

  @override
  String toString() => message;
}

/// 清理临时的 Cookie 串，避免把 WebView 中间态/非法字符写进存储或请求头。
String sanitizeCookieHeader(String? cookie) {
  if (cookie == null || cookie.trim().isEmpty) return '';
  var text = cookie.trim();
  if (text.toLowerCase().startsWith('cookie:')) {
    text = text.substring('cookie:'.length).trim();
  }
  final entries = <String, String>{};
  for (final raw in text.split(RegExp(r'[;\r\n]'))) {
    final part = raw.trim();
    final eq = part.indexOf('=');
    if (eq <= 0) continue;
    final name = part.substring(0, eq).trim();
    final value = part.substring(eq + 1).trim();
    if (name.isEmpty) continue;
    if (!RegExp(r"^[A-Za-z0-9!#$%&'*+\-.^_`|~]+$").hasMatch(name)) continue;
    if (value.isEmpty || value.toLowerCase() == 'undefined' || value.toLowerCase() == 'null') {
      continue;
    }
    if (value.codeUnits.any((c) => c < 0x20 || c == 0x7f)) continue;
    entries.putIfAbsent(name, () => value);
  }
  final keys = entries.keys.toList()..sort();
  return keys.map((k) => '$k=${entries[k]}').join('; ');
}

String cookieValue(String cookie, String name) {
  for (final raw in cookie.split(';')) {
    final part = raw.trim();
    final eq = part.indexOf('=');
    if (eq <= 0) continue;
    if (part.substring(0, eq).trim() == name) {
      return part.substring(eq + 1).trim();
    }
  }
  return '';
}

/// 解析并合并响应里的 Set-Cookie（只更新关心的 Cookie 名）。
String mergeSetCookies(String cookie, String? setCookieHeader, Set<String> names) {
  if (setCookieHeader == null || setCookieHeader.trim().isEmpty) return cookie;
  final values = <String, String>{};
  for (final raw in cookie.split(';')) {
    final part = raw.trim();
    final eq = part.indexOf('=');
    if (eq > 0) values[part.substring(0, eq).trim()] = part.substring(eq + 1).trim();
  }
  for (final item in splitSetCookieHeader(setCookieHeader)) {
    final kv = item.split(';').first.trim();
    final eq = kv.indexOf('=');
    if (eq <= 0) continue;
    final name = kv.substring(0, eq).trim();
    final value = kv.substring(eq + 1).trim();
    if (names.contains(name) && value.isNotEmpty) values[name] = value;
  }
  return values.entries.map((e) => '${e.key}=${e.value}').join('; ');
}

List<String> splitSetCookieHeader(String header) {
  final result = <String>[];
  var start = 0;
  for (var i = 0; i < header.length; i++) {
    if (header[i] == ',' && i + 1 < header.length) {
      final rest = header.substring(i + 1);
      if (RegExp(r'^\s*[A-Za-z0-9_\-#]+=').hasMatch(rest)) {
        result.add(header.substring(start, i).trim());
        start = i + 1;
      }
    }
  }
  final tail = header.substring(start).trim();
  if (tail.isNotEmpty) result.add(tail);
  return result;
}

String formatBytes(int size) {
  if (size <= 0) return '未知大小';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = size.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
}
