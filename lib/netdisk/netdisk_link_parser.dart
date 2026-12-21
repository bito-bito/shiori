import 'netdisk_models.dart';

/// 从用户粘贴的文字中识别百度网盘 / 夸克网盘分享链接和提取码。
class NetdiskLinkParser {
  static final _urlRe = RegExp(
    r'''https?://[^\s<>"']+''',
    caseSensitive: false,
  );
  static final _pwdTextRe = RegExp(
    r'(?:提取码|密码|访问码|passcode|pwd)\s*[:：=]?\s*([A-Za-z0-9]{4})',
    caseSensitive: false,
  );

  static NetdiskLink parse(String input) {
    final text = input.trim();
    if (text.isEmpty) {
      throw const NetdiskImportException('请粘贴百度网盘或夸克网盘分享链接');
    }
    for (final match in _urlRe.allMatches(text)) {
      var raw = match.group(0)!;
      raw = raw.replaceFirst(RegExp(r'[),.;，。；、]+$'), '');
      final uri = Uri.tryParse(raw);
      if (uri == null) continue;
      final link = _fromUri(uri, text);
      if (link != null) return link;
    }
    throw const NetdiskImportException('没有识别到百度网盘或夸克网盘分享链接');
  }

  static NetdiskLink? _fromUri(Uri uri, String originalText) {
    final host = uri.host.toLowerCase();
    if (host == 'pan.baidu.com' ||
        host == 'yun.baidu.com' ||
        host.endsWith('.pan.baidu.com')) {
      String? shareId;
      final segments = uri.pathSegments.where((e) => e.isNotEmpty).toList();
      if (segments.length >= 2 && segments[0] == 's') {
        shareId = segments[1];
      } else if (segments.length >= 2 && segments[0] == 'share' && segments[1] == 'init') {
        shareId = uri.queryParameters['surl'];
      }
      if (shareId == null || shareId.isEmpty) return null;
      return NetdiskLink(
        provider: NetdiskProvider.baidu,
        shareId: shareId,
        passcode: _passcode(uri, originalText),
        uri: uri,
      );
    }
    if (host == 'pan.quark.cn' ||
        host == 'drive.quark.cn' ||
        host.endsWith('.quark.cn')) {
      final segments = uri.pathSegments.where((e) => e.isNotEmpty).toList();
      if (segments.length < 2 || segments[0] != 's') return null;
      final id = segments[1];
      if (id.isEmpty) return null;
      return NetdiskLink(
        provider: NetdiskProvider.quark,
        shareId: id,
        passcode: _passcode(uri, originalText),
        uri: uri,
      );
    }
    return null;
  }

  static String _passcode(Uri uri, String originalText) {
    final fromQuery = uri.queryParameters['pwd'] ?? uri.queryParameters['passcode'];
    if (fromQuery != null && fromQuery.trim().isNotEmpty) {
      return fromQuery.trim();
    }
    final match = _pwdTextRe.firstMatch(originalText);
    return match?.group(1)?.trim() ?? '';
  }
}
