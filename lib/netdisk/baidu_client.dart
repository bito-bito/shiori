import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../core/net_config.dart';
import 'netdisk_models.dart';

class BaiduListing {
  const BaiduListing({
    required this.title,
    required this.shareId,
    required this.uk,
    required this.files,
  });

  final String title;
  final String shareId;
  final String uk;
  final List<NetdiskFile> files;
}

/// 百度网盘分享与下载接口（BDUSS/STOKEN 登录）。
///
/// 百度分享下载需要登录。为避免把复杂的 `locatedownload` 签名搬进 App，
/// 这里采用“临时转存到本人网盘 → filemetas 取 dlink → 下载后删除”的路径。
class BaiduClient {
  BaiduClient({http.Client? client}) : _client = client;

  final http.Client? _client;
  final Map<String, String> _bdstokenCache = {};

  static const _appId = '250528';
  static const _webUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';
  static const _netdiskUa =
      'netdisk;12.24.6;piano;android-android;16;JSbridge4.4.0;jointBridge;1.1.0';

  Future<String> validateLogin(String cookie) async {
    final clean = sanitizeCookieHeader(cookie);
    if (clean.isEmpty) {
      throw const NetdiskImportException('还没有登录百度网盘', loginRequired: true);
    }
    final result = await _templateVariable(clean, '["uk"]');
    final uk = '${result['uk'] ?? ''}'.trim();
    if (uk.isEmpty) {
      throw const NetdiskImportException(
        '百度登录状态不完整，请重新登录',
        loginRequired: true,
      );
    }
    return uk;
  }

  Future<String> verifyShare({
    required String surl,
    required String passcode,
    required String cookie,
  }) async {
    final body = 'pwd=${Uri.encodeQueryComponent(passcode)}&vcode_str=&vcode=';
    final res = await _postForm(
      Uri.parse('https://pan.baidu.com/share/verify?surl=$surl'),
      body,
      cookie: cookie,
      referer: 'https://pan.baidu.com/s/$surl',
    );
    final map = _decodeJson(res, '百度提取码验证');
    final errno = int.tryParse('${map['errno'] ?? 0}') ?? 0;
    if (errno == -12) {
      throw const NetdiskImportException(
        '百度提取码错误，请检查后重试',
        passwordRequired: true,
      );
    }
    if (errno != 0) {
      throw _baiduError(map, '百度提取码验证失败');
    }
    final randsk = '${map['randsk'] ?? ''}'.trim();
    if (randsk.isEmpty) {
      throw const NetdiskImportException('百度没有返回分享访问凭证');
    }
    return randsk;
  }

  Future<BaiduListing> listFolder({
    required String surl,
    required String dir,
    required String sekey,
    required String cookie,
    String? shareId,
    String? uk,
    String folder = '',
  }) async {
    final files = <NetdiskFile>[];
    String title = '';
    String resolvedShareId = shareId ?? '';
    String resolvedUk = uk ?? '';
    for (var page = 1; page <= 20; page++) {
      final root = (dir.isEmpty || dir == '/') ? '1' : '0';
      final sekeyPart = sekey.isEmpty ? '' : '&sekey=$sekey';
      final uri = Uri.parse(
        'https://pan.baidu.com/rest/2.0/xpan/share?method=list'
        '&shorturl=$surl&page=$page&num=100&root=$root'
        '&dir=${Uri.encodeQueryComponent(dir.isEmpty ? '/' : dir)}$sekeyPart',
      );
      final authCookie = _withSekey(cookie, sekey);
      final res = await _get(
        uri,
        cookie: authCookie,
        referer: 'https://pan.baidu.com/s/$surl',
      );
      final map = _decodeJson(res, '百度分享文件列表');
      final errno = int.tryParse('${map['errno'] ?? 0}') ?? 0;
      if (errno != 0) {
        if (errno == -6) {
          throw _baiduError(map, '百度登录已失效');
        }
        if (sekey.isEmpty) {
          throw _baiduError(
            map,
            '这个百度分享需要提取码',
            passwordRequired: true,
          );
        }
        throw _baiduError(map, '百度分享文件列表失败');
      }
      if (title.isEmpty) title = '${map['title'] ?? ''}'.trim();
      if (resolvedShareId.isEmpty) resolvedShareId = '${map['share_id'] ?? ''}'.trim();
      if (resolvedUk.isEmpty) resolvedUk = '${map['uk'] ?? ''}'.trim();
      final list = map['list'];
      if (list is! List) break;
      for (final raw in list) {
        if (raw is! Map) continue;
        final isDir = raw['isdir'] == 1 || raw['isdir'] == '1';
        final path = '${raw['path'] ?? ''}'.trim();
        final fsId = '${raw['fs_id'] ?? ''}'.trim();
        final id = isDir ? path : fsId;
        if (id.isEmpty) continue;
        files.add(NetdiskFile(
          provider: NetdiskProvider.baidu,
          id: id,
          name: '${raw['server_filename'] ?? ''}',
          size: int.tryParse('${raw['size'] ?? 0}') ?? 0,
          isDir: isDir,
          path: path,
          folder: folder,
          shareId: surl,
          baiduShareId: resolvedShareId,
          baiduUk: resolvedUk,
          baiduSekey: sekey,
        ));
      }
      if (list.length < 100) break;
    }
    return BaiduListing(
      title: title,
      shareId: resolvedShareId,
      uk: resolvedUk,
      files: files,
    );
  }

  Future<NetdiskDownload> downloadFile(
    NetdiskFile file, {
    required String cookie,
  }) async {
    if (cookie.trim().isEmpty) {
      throw const NetdiskImportException(
        '百度下载需要登录，请先登录百度网盘',
        loginRequired: true,
      );
    }
    final bdstoken = await _bdstoken(cookie);
    final shareId = file.baiduShareId ?? '';
    final uk = file.baiduUk ?? '';
    final sekey = file.baiduSekey ?? '';
    if (shareId.isEmpty || uk.isEmpty || file.id.isEmpty) {
      throw const NetdiskImportException('百度分享信息不完整，请重新解析链接');
    }
    final authCookie = _withSekey(cookie, sekey);
    final transferUri = Uri.parse(
      'https://pan.baidu.com/share/transfer?shareid=$shareId&from=$uk'
      '&channel=chunlei&sekey=$sekey&ondup=newcopy&web=1&app_id=$_appId'
      '&bdstoken=${Uri.encodeQueryComponent(bdstoken)}&clienttype=0',
    );
    final transferRes = await _postForm(
      transferUri,
      'fsidlist=${Uri.encodeQueryComponent(jsonEncode([file.id]))}'
      '&path=${Uri.encodeQueryComponent('/')}',
      cookie: authCookie,
      referer: 'https://pan.baidu.com/s/',
      origin: 'https://pan.baidu.com',
    );
    final transferMap = _decodeJson(transferRes, '百度临时转存');
    final errno = int.tryParse('${transferMap['errno'] ?? 0}') ?? 0;
    if (errno != 0) {
      throw _baiduError(transferMap, '百度临时转存失败');
    }
    final extra = transferMap['extra'];
    final list = extra is Map ? extra['list'] : null;
    final first = list is List && list.isNotEmpty && list.first is Map
        ? list.first as Map
        : null;
    final newFsId = '${first?['to_fs_id'] ?? ''}'.trim();
    final newPath = '${first?['to'] ?? ''}'.trim();
    if (newFsId.isEmpty || newPath.isEmpty) {
      throw const NetdiskImportException('百度转存后没有返回文件信息');
    }

    try {
      final fsids = Uri.encodeQueryComponent(jsonEncode([newFsId]));
      final metaUri = Uri.parse(
        'https://pan.baidu.com/api/filemetas?dlink=1&fsids=$fsids'
        '&bdstoken=${Uri.encodeQueryComponent(bdstoken)}&clienttype=0'
        '&app_id=$_appId&web=1',
      );
      final metaRes = await _get(metaUri, cookie: cookie);
      final metaMap = _decodeJson(metaRes, '百度获取下载地址');
      final metaErrno = int.tryParse('${metaMap['errno'] ?? 0}') ?? 0;
      if (metaErrno != 0) {
        throw _baiduError(metaMap, '百度获取下载地址失败');
      }
      final info = metaMap['info'];
      final dlink = info is List && info.isNotEmpty && info.first is Map
          ? '${(info.first as Map)['dlink'] ?? ''}'.trim()
          : '';
      if (dlink.isEmpty) {
        throw const NetdiskImportException('百度没有返回下载地址');
      }
      return NetdiskDownload(
        url: Uri.parse(dlink),
        headers: {
          'User-Agent': _netdiskUa,
          'Cookie': cookie,
          'Referer': 'https://pan.baidu.com/',
        },
        createdPath: newPath,
        createdFsId: newFsId,
      );
    } catch (_) {
      // 取链失败时也要尽量清理临时副本。
      await deletePath(newPath, cookie);
      rethrow;
    }
  }

  /// 删除下载时临时转存到本人网盘的文件（最佳努力）。
  Future<bool> deletePath(String path, String cookie) async {
    if (path.trim().isEmpty) return true;
    try {
      final bdstoken = await _bdstoken(cookie);
      final body =
          'filelist=${Uri.encodeQueryComponent(jsonEncode([path]))}';
      final uri = Uri.parse(
        'https://pan.baidu.com/api/filemanager?async=2&onnest=fail'
        '&opera=delete&bdstoken=${Uri.encodeQueryComponent(bdstoken)}'
        '&newVerify=1&clienttype=0&app_id=$_appId&web=1',
      );
      final res = await _postForm(
        uri,
        body,
        cookie: cookie,
        referer: 'https://yun.baidu.com/disk/main',
      );
      final map = _decodeJson(res, '百度清理临时文件');
      return (int.tryParse('${map['errno'] ?? 0}') ?? 0) == 0;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> _templateVariable(
    String cookie,
    String fields,
  ) async {
    final uri = Uri.parse(
      'https://pan.baidu.com/api/gettemplatevariable'
      '?clienttype=0&app_id=$_appId&web=1'
      '&fields=${Uri.encodeQueryComponent(fields)}',
    );
    final res = await _get(uri, cookie: cookie);
    final map = _decodeJson(res, '百度登录校验');
    final errno = int.tryParse('${map['errno'] ?? 0}') ?? 0;
    if (errno != 0) throw _baiduError(map, '百度登录校验失败');
    final result = map['result'];
    if (result is Map) return result.cast<String, dynamic>();
    return <String, dynamic>{};
  }

  Future<String> _bdstoken(String cookie) async {
    final clean = sanitizeCookieHeader(cookie);
    final cached = _bdstokenCache[clean];
    if (cached != null && cached.isNotEmpty) return cached;
    final result = await _templateVariable(clean, '["bdstoken"]');
    final token = '${result['bdstoken'] ?? ''}'.trim();
    if (token.isEmpty) {
      throw const NetdiskImportException('百度没有返回 bdstoken');
    }
    _bdstokenCache[clean] = token;
    return token;
  }

  Future<http.Response> _send(
    Future<http.Response> Function(http.Client client) call,
  ) async {
    final client = _client ?? NetConfig.instance.createClient();
    final ownsClient = _client == null;
    try {
      return await call(client).timeout(NetConfig.instance.timeout);
    } on TimeoutException {
      throw const NetdiskImportException('百度请求超时，请检查网络或代理');
    } on NetdiskImportException {
      rethrow;
    } on SocketException {
      throw const NetdiskImportException('连接百度失败，请检查网络或代理');
    } catch (e) {
      throw NetdiskImportException('百度请求失败：$e');
    } finally {
      if (ownsClient) client.close();
    }
  }

  Future<http.Response> _get(
    Uri uri, {
    required String cookie,
    String? referer,
  }) =>
      _send((client) => client.get(uri, headers: {
            'Cookie': cookie,
            'User-Agent': _webUa,
            if (referer != null) 'Referer': referer,
          }));

  Future<http.Response> _postForm(
    Uri uri,
    String body, {
    required String cookie,
    String? referer,
    String? origin,
  }) =>
      _send((client) => client.post(
            uri,
            headers: {
              'Cookie': cookie,
              'User-Agent': _webUa,
              'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
              if (referer != null) 'Referer': referer,
              if (origin != null) 'Origin': origin,
            },
            body: body,
          ));

  String _withSekey(String cookie, String sekey) {
    if (sekey.isEmpty) return cookie;
    if (RegExp(r'(?:^|;\s*)BDCLND=').hasMatch(cookie)) return cookie;
    return '$cookie; BDCLND=$sekey';
  }

  Map<String, dynamic> _decodeJson(http.Response res, String operation) {
    try {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is Map) return decoded.cast<String, dynamic>();
    } catch (_) {}
    final body = utf8.decode(res.bodyBytes, allowMalformed: true).toLowerCase();
    if (res.statusCode == 401 ||
        res.statusCode == 403 ||
        body.contains('passport.baidu.com') ||
        body.contains('login')) {
      throw const NetdiskImportException(
        '百度登录已失效，请重新登录',
        loginRequired: true,
      );
    }
    throw NetdiskImportException('$operation返回格式不对（HTTP ${res.statusCode}）');
  }

  NetdiskImportException _baiduError(
    Map<String, dynamic> map,
    String fallback, {
    bool passwordRequired = false,
  }) {
    final errno = int.tryParse('${map['errno'] ?? 0}') ?? 0;
    final message = '${map['err_msg'] ?? map['show_msg'] ?? map['errmsg'] ?? ''}'
        .trim();
    if (errno == -6) {
      return const NetdiskImportException(
        '百度登录已失效，请重新登录',
        loginRequired: true,
      );
    }
    if (errno == -12 || passwordRequired) {
      return NetdiskImportException(
        message.isEmpty ? '百度分享需要提取码或提取码错误' : message,
        passwordRequired: true,
      );
    }
    return NetdiskImportException(
      message.isEmpty ? '$fallback（errno $errno）' : message,
    );
  }
}
