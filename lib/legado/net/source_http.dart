import 'dart:convert';

import 'package:fast_gbk/fast_gbk.dart';
import 'package:http/http.dart' as http;

import '../../core/net_config.dart';
import '../cookies.dart';
import 'analyze_url.dart';

/// 书源请求：走应用的 NetConfig（代理/超时统一），而不是自己再建一个客户端。
class SourceHttp {
  SourceHttp._();

  static final SourceHttp instance = SourceHttp._();

  static const _ua =
      'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/120.0.0.0 Mobile Safari/537.36';

  Future<SourceResponse> fetch(
    AnalyzeRequest req, {
    String sourceKey = '',
  }) async {
    final url = req.url.trim();
    if (url.isEmpty ||
        !(url.startsWith('http://') || url.startsWith('https://'))) {
      throw ArgumentError.value(
        req.url,
        'url',
        'book-source request needs an absolute http(s) URL '
            '(JS searchUrl may have failed to resolve)',
      );
    }

    final client = NetConfig.instance.createClient();
    try {
      final request = http.Request(req.method, Uri.parse(url));
      request.headers.addAll({
        'User-Agent': _ua,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,application/json,*/*;q=0.8',
        'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
      });
      request.headers.addAll(req.headers);

      final hasContentType =
          request.headers.keys.any((k) => k.toLowerCase() == 'content-type');
      if (req.method == 'POST' && !hasContentType) {
        request.headers['Content-Type'] = 'application/x-www-form-urlencoded';
      }

      final body = req.body;
      if (body is String) {
        request.body = body;
      } else if (body != null) {
        request.body = jsonEncode(body);
      }

      // 附带 Cookie：自动收集的 + 用户手动粘贴的
      final uri = Uri.parse(url);
      final cookieHeader =
          LegadoCookieStore.instance.headerFor(sourceKey, uri);
      if (cookieHeader.isNotEmpty) {
        final existingKey = request.headers.keys.firstWhere(
          (k) => k.toLowerCase() == 'cookie',
          orElse: () => '',
        );
        if (existingKey.isEmpty) {
          request.headers['Cookie'] = cookieHeader;
        } else {
          request.headers[existingKey] =
              '${request.headers[existingKey]}; $cookieHeader';
        }
      }

      final streamed =
          await client.send(request).timeout(NetConfig.instance.timeout);
      final res =
          await http.Response.fromStream(streamed).timeout(NetConfig.instance.timeout);
      final setCookie = res.headers['set-cookie'];
      if (setCookie != null && sourceKey.isNotEmpty) {
        try {
          await LegadoCookieStore.instance
              .saveFromResponse(sourceKey, uri, setCookie);
        } catch (_) {
          // Cookie 持久化失败不应影响正文请求本身
        }
      }
      final bytes = res.bodyBytes;
      final ctype = (res.headers['content-type'] ?? '').toLowerCase();

      var charset = req.charset.toLowerCase();
      if (charset.isEmpty || charset == 'utf-8') {
        charset = _charsetFrom(ctype, '');
      }
      if (charset.isEmpty) {
        charset = _sniffCharset(bytes) ?? 'utf-8';
      }
      final bodyText = _decode(bytes, charset);

      return SourceResponse(
        url: url,
        body: bodyText,
        contentType: ctype,
        statusCode: res.statusCode,
      );
    } finally {
      client.close();
    }
  }

  String _charsetFrom(String contentType, String fallback) {
    final m = RegExp(r'charset=([^\s;]+)', caseSensitive: false)
        .firstMatch(contentType);
    if (m != null) return m.group(1)!.replaceAll('"', '').toLowerCase();
    return fallback.toLowerCase();
  }

  /// Peek at the first ~2KB as latin1 to find <meta charset=...>
  String? _sniffCharset(List<int> bytes) {
    if (bytes.isEmpty) return null;
    final head = latin1.decode(
      bytes.take(bytes.length > 2048 ? 2048 : bytes.length).toList(),
      allowInvalid: true,
    );
    final m1 = RegExp(
      r'''charset\s*=\s*["']?([a-zA-Z0-9_\-]+)''',
      caseSensitive: false,
    ).firstMatch(head);
    if (m1 != null) return m1.group(1)!.toLowerCase();
    final m2 = RegExp(
      r'''encoding\s*=\s*["']?([a-zA-Z0-9_\-]+)''',
      caseSensitive: false,
    ).firstMatch(head);
    if (m2 != null) return m2.group(1)!.toLowerCase();
    return null;
  }

  String _decode(List<int> bytes, String charset) {
    final c = charset.toLowerCase().replaceAll('_', '-');
    try {
      if (c.contains('gb2312') ||
          c.contains('gbk') ||
          c.contains('gb18030') ||
          c == 'gb2312' ||
          c == 'gbk') {
        try {
          return gbk.decode(bytes);
        } catch (_) {
          // fall through
        }
      }
      if (c.contains('big5')) {
        try {
          return gbk.decode(bytes);
        } catch (_) {}
      }
      if (c.contains('latin') || c.contains('iso-8859-1') || c == 'ascii') {
        return latin1.decode(bytes, allowInvalid: true);
      }
      return utf8.decode(bytes, allowMalformed: true);
    } catch (_) {
      try {
        return gbk.decode(bytes);
      } catch (_) {
        try {
          return utf8.decode(bytes, allowMalformed: true);
        } catch (_) {
          return latin1.decode(bytes, allowInvalid: true);
        }
      }
    }
  }
}
