import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:pointycastle/export.dart' as pc;

import '../core/models.dart';
import '../core/net_config.dart';

/// JS 与 Dart 之间的通道。
///
/// [call] 是唯一的入口：JS 侧 `__native(payload)`。
/// 取值类操作（DOM、cookie、编解码）同步返回；网络请求返回 Future，
/// 在 JS 侧表现为 Promise。
class JsBridge {
  JsBridge({this.sourceKey = '', this.onLog});

  final String sourceKey;
  final void Function(String message)? onLog;

  /// 一次搜索的字段范围。只对禁漫源生效：在 `/search` 请求上追加
  /// `main_tag`，源脚本本身无需改动。
  SearchScope searchScope = SearchScope.all;

  static const _ua =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 '
      '(KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1';

  final http.Client _client = NetConfig.instance.createClient();
  final Map<int, dom.Node> _nodes = {};
  final Map<String, Map<String, String>> _cookies = {};
  final Map<String, dynamic> _data = {};
  int _seq = 1;

  dynamic call(dynamic arg) {
    if (arg is! Map) return null;
    final req = arg.cast<String, dynamic>();
    final op = (req['op'] as String?) ?? '';
    switch (op) {
      case 'http':
        return _http(req);
      case 'httpBytes':
        return _http(req, wantBytes: true);
      default:
        return _sync(op, req);
    }
  }

  dynamic _sync(String op, Map<String, dynamic> req) {
    switch (op) {
      case 'doc':
        final doc = html_parser.parse((req['html'] as String?) ?? '');
        return _store(doc);
      case 'qs':
        return _store(_selectOne(_node(req['h']), req['sel'] as String));
      case 'qsa':
        return _selectAll(_node(req['h']), req['sel'] as String)
            .map((e) => _store(e))
            .toList();
      case 'byid':
        return _store(_selectOne(_node(req['h']), '#${req['id']}'));
      case 'text':
        return _node(req['h'])?.text ?? '';
      case 'attrs':
        final n = _node(req['h']);
        if (n is! dom.Element) return <String, String>{};
        return n.attributes.map((k, v) => MapEntry(k.toString(), v));
      case 'html':
        final n = _node(req['h']);
        if (n is! dom.Element) return '';
        return n.innerHtml;
      case 'outer':
        final n = _node(req['h']);
        if (n is! dom.Element) return '';
        return n.outerHtml;
      case 'children':
        return _childElements(_node(req['h'])).map((e) => _store(e)).toList();
      case 'class':
        final n = _node(req['h']);
        if (n is! dom.Element) return const <String>[];
        return (n.attributes['class'] ?? '').split(RegExp(r'\s+'))
          ..removeWhere((e) => e.isEmpty);
      case 'id':
        final n = _node(req['h']);
        return n is dom.Element ? n.id : '';
      case 'name':
        final n = _node(req['h']);
        return n is dom.Element ? n.localName : '';
      case 'parent':
        final n = _node(req['h']);
        final p = n?.parent;
        return p == null ? -1 : _store(p);
      case 'prev':
        final n = _node(req['h']);
        if (n is! dom.Element) return -1;
        final p = n.previousElementSibling;
        return p == null ? -1 : _store(p);
      case 'next':
        final n = _node(req['h']);
        if (n is! dom.Element) return -1;
        final p = n.nextElementSibling;
        return p == null ? -1 : _store(p);
      case 'dispose':
        _nodes.clear();
        return true;
      case 'cookie.set':
        final url = req['url'] as String? ?? '';
        final host = Uri.tryParse(url)?.host ?? url;
        final jar = _cookies.putIfAbsent(host, () => {});
        for (final c in (req['cookies'] as List? ?? const [])) {
          if (c is Map && c['name'] != null) {
            jar['${c['name']}'] = '${c['value']}';
          }
        }
        return true;
      case 'cookie.get':
        final host = Uri.tryParse(req['url'] as String? ?? '')?.host ?? '';
        return (_cookies[host] ?? const <String, String>{})
            .entries
            .map((e) => {'name': e.key, 'value': e.value, 'domain': host})
            .toList();
      case 'cookie.clear':
        _cookies.remove(Uri.tryParse(req['url'] as String? ?? '')?.host ?? '');
        return true;
      case 'b64.encode':
        return base64Encode(utf8.encode('${req['s']}'));
      case 'b64.decode':
        return base64Decode('${req['s']}');
      case 'utf8.encode':
        return utf8.encode('${req['s']}');
      case 'utf8.decode':
        return utf8.decode(_bytes(req['s']), allowMalformed: true);
      case 'hex.encode':
        return _bytes(req['s']).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      case 'hash':
        // 注意：Venera 的 Convert.md5 返回的是原始字节，不是 hex 字符串。
        // 源里普遍这样用：hexEncode(md5(encodeUtf8(secret)))，语义错了整个解密就废了。
        final alg = (req['alg'] as String?) ?? 'md5';
        final bytes = _bytes(req['s']);
        final d = switch (alg) {
          'sha1' => crypto.sha1.convert(bytes),
          'sha256' => crypto.sha256.convert(bytes),
          'sha512' => crypto.sha512.convert(bytes),
          _ => crypto.md5.convert(bytes),
        };
        return Uint8List.fromList(d.bytes);
      case 'aes.decrypt':
        return _aesDecrypt(req);
      case 'log':
        debugPrint('[js:$sourceKey] ${req['msg']}');
        onLog?.call('${req['msg']}');
        return null;
      case 'ui.msg':
        debugPrint('[js-ui:$sourceKey] ${req['msg']}');
        return null;
      case 'ui.url':
        return null;
      case 'uuid':
        return '${DateTime.now().microsecondsSinceEpoch}-${_seq++}';
      case 'data.get':
        return _data[req['key']];
      case 'data.set':
        _data['${req['key']}'] = req['value'];
        return null;
      case 'data.del':
        _data.remove(req['key']);
        return null;
      case 'setting.get':
        return _data['setting:${req['key']}'];
      default:
        debugPrint('[js:$sourceKey] 未实现的调用: $op');
        return null;
    }
  }

  Future<dynamic> _http(Map<String, dynamic> req, {bool wantBytes = false}) async {
    final method = ((req['method'] as String?) ?? 'GET').toUpperCase();
    var urlStr = req['url'] as String? ?? '';
    if (sourceKey == 'jm' && searchScope.jmMainTag > 0) {
      urlStr = applyJmSearchScope(urlStr, searchScope);
    }
    final headers = <String, String>{};
    final rawHeaders = req['headers'];
    if (rawHeaders is Map) {
      rawHeaders.forEach((k, v) {
        if (v != null) headers['$k'] = '$v';
      });
    }
    headers.putIfAbsent('User-Agent', () => _ua);

    final host = Uri.tryParse(urlStr)?.host ?? '';
    final jar = _cookies[host];
    if (jar != null && jar.isNotEmpty) {
      headers['Cookie'] = jar.entries.map((e) => '${e.key}=${e.value}').join('; ');
    }

    Uint8List? body;
    final data = req['data'];
    if (data is String) {
      body = Uint8List.fromList(utf8.encode(data));
    } else if (data is List) {
      body = Uint8List.fromList(data.map((e) => (e as num).toInt()).toList());
    }

    final uri = Uri.parse(urlStr);
    final http.Response res;
    try {
      res = await _client
          .send(http.Request(method, uri)
            ..headers.addAll(headers)
            ..bodyBytes = body ?? Uint8List(0))
          .then(http.Response.fromStream)
          .timeout(NetConfig.instance.timeout);
    } catch (e) {
      throw '网络请求失败（$method $urlStr）：$e';
    }

    // 保存响应里的 Set-Cookie
    final setCookie = res.headers['set-cookie'];
    if (setCookie != null) {
      final j = _cookies.putIfAbsent(host, () => {});
      for (final part in setCookie.split(',')) {
        final kv = part.split(';').first.split('=');
        if (kv.length >= 2) j[kv[0].trim()] = kv.sublist(1).join('=').trim();
      }
    }

    final respHeaders = <String, String>{};
    res.headers.forEach((k, v) => respHeaders[k] = v);

    if (wantBytes) {
      return {
        'status': res.statusCode,
        'headers': respHeaders,
        'body': res.bodyBytes,
      };
    }
    return {
      'status': res.statusCode,
      'headers': respHeaders,
      'body': _decodeText(res),
    };
  }

  String _decodeText(http.Response res) {
    final ct = res.headers['content-type'] ?? '';
    final m = RegExp(r'charset=([\w-]+)').firstMatch(ct);
    final charset = m?.group(1)?.toLowerCase();
    if (charset != null && charset != 'utf-8' && charset != 'utf8') {
      try {
        return latin1.decode(res.bodyBytes);
      } catch (_) {}
    }
    return utf8.decode(res.bodyBytes, allowMalformed: true);
  }

  int _store(dom.Node? n) {
    if (n == null) return -1;
    final id = _seq++;
    _nodes[id] = n;
    return id;
  }

  dom.Node? _node(dynamic h) => h is int ? _nodes[h] : null;

  // Document 在 package:html 里不是 Element，但一样支持选择器，
  // 所以这里统一收口，避免每个 op 都判断一次类型。
  dom.Element? _selectOne(dom.Node? n, String sel) {
    if (n is dom.Document) return n.querySelector(sel);
    if (n is dom.Element) return n.querySelector(sel);
    return null;
  }

  List<dom.Element> _selectAll(dom.Node? n, String sel) {
    if (n is dom.Document) return n.querySelectorAll(sel);
    if (n is dom.Element) return n.querySelectorAll(sel);
    return const [];
  }

  List<dom.Element> _childElements(dom.Node? n) {
    if (n is dom.Element) return n.children;
    if (n is dom.Document) return n.nodes.whereType<dom.Element>().toList();
    return const [];
  }

  Uint8List _bytes(dynamic v) {
    if (v is Uint8List) return v;
    if (v is List) return Uint8List.fromList(v.map((e) => (e as num).toInt()).toList());
    if (v is String) return Uint8List.fromList(utf8.encode(v));
    return Uint8List(0);
  }

  /// 把源声明的 settings 默认值灌进来，源的 loadSetting 才有东西可用。
  /// 不做这一步，`loadSetting('apiDomain')` 会返回 undefined，
  /// 有些源拿它拼域名就会直接崩。
  void seedSettings(dynamic settings) {
    if (settings is! Map) return;
    settings.forEach((k, v) {
      if (v is Map && v.containsKey('default')) {
        _data['setting:$k'] = v['default'];
      }
    });
  }

  /// 修改源设置（例如禁漫的 apiDomain 线路）。只影响当前源实例的内存值。
  void setSetting(String key, dynamic value) {
    _data['setting:$key'] = value;
  }

  /// AES 解密（ECB / CBC / CFB / OFB）。不少站点把接口数据整段加密，
  /// 源依赖 Convert.decryptAes* 来还原，缺了它整个源就崩在 init 里。
  Uint8List _aesDecrypt(Map<String, dynamic> req) {
    final mode = (req['mode'] as String?) ?? 'ecb';
    final key = _bytes(req['key']);
    final data = _bytes(req['value']);
    final iv = _bytes(req['iv']);

    pc.BlockCipher engine = pc.AESEngine();
    pc.CipherParameters params;
    if (mode == 'cbc') {
      engine = pc.CBCBlockCipher(engine);
      params = pc.ParametersWithIV(pc.KeyParameter(key), iv);
    } else if (mode == 'cfb') {
      engine = pc.CFBBlockCipher(engine, 128);
      params = pc.ParametersWithIV(pc.KeyParameter(key), iv);
    } else if (mode == 'ofb') {
      engine = pc.OFBBlockCipher(engine, 128);
      params = pc.ParametersWithIV(pc.KeyParameter(key), iv);
    } else {
      params = pc.KeyParameter(key);
    }
    final cipher = pc.PaddedBlockCipherImpl(pc.PKCS7Padding(), engine);
    cipher.init(false, pc.PaddedBlockCipherParameters(params, null));
    return Uint8List.fromList(cipher.process(data));
  }

  void dispose() {
    _client.close();
    _nodes.clear();
  }
}

/// 把搜索字段范围写进禁漫搜索地址的 `main_tag` 参数。
/// 只处理 `/search` 且带 `search_query` 的地址，其它请求原样返回。
String applyJmSearchScope(String url, SearchScope scope) {
  if (scope.jmMainTag <= 0) return url;
  final uri = Uri.tryParse(url);
  if (uri == null) return url;
  if (!uri.path.endsWith('/search')) return url;
  if (!uri.queryParameters.containsKey('search_query')) return url;
  final params = Map<String, String>.from(uri.queryParameters);
  params['main_tag'] = '${scope.jmMainTag}';
  return uri.replace(queryParameters: params).toString();
}
