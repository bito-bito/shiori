import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_qjs/flutter_qjs.dart';

import '../rule/analyze_rule.dart';

/// Legado 规则的 JS 执行器。
///
/// 移植自 leetomlee123/book（Apache-2.0）的 js_analyzer，运行时换成 flutter_qjs。
/// 支持：
/// - `@js:` / `<js>` 规则
/// - 绑定 result / baseUrl / src / source / java
/// - 常见 `java.*` 的桩实现（ajax/put/get/t2s 等；网络型 API 不支持）
class JsEngine {
  JsEngine._();
  static final JsEngine instance = JsEngine._();

  FlutterQjs? _rt;
  bool _failed = false;
  String _loadedJsLib = '';

  FlutterQjs? get _runtime {
    if (_failed) return null;
    if (_rt != null) return _rt;
    try {
      final rt = FlutterQjs(
        stackSize: 2 * 1024 * 1024,
        timeout: 15000,
        memoryLimit: 64 * 1024 * 1024,
      );
      rt.dispatch();
      try {
        final init = rt.evaluate(_prelude);
        if (init is Future) {
          // 预置脚本不会返回 Promise；这里不等待，避免阻塞 UI。
        }
      } catch (e) {
        if (kDebugMode) debugPrint('[LegadoJs] prelude error: $e');
      }
      _rt = rt;
      return _rt;
    } catch (e) {
      _failed = true;
      if (kDebugMode) debugPrint('[LegadoJs] runtime unavailable: $e');
      return null;
    }
  }

  static const String _prelude = r'''
var java = {
  getString: function(x){ return String(x==null?'':x); },
  getElement: function(x){ return null; },
  setContent: function(x){},
  ajax: function(){ return ''; },
  post: function(){ return ''; },
  connect: function(){ return ''; },
  log: function(){},
  toast: function(msg){},
  longToast: function(msg){},
  put: function(k,v){},
  get: function(k){ return ''; },
  base64Encode: function(s){ return ''; },
  base64Decode: function(s){ return ''; },
  md5Encode: function(s){ return ''; },
  md5Encode16: function(s){ return ''; },
  hexEncode: function(s){ return ''; },
  hexDecode: function(s){ return s; },
  t2s: function(s){ return String(s==null?'':s); },
  s2t: function(s){ return String(s==null?'':s); },
  cacheFile: function(u){ return ''; },
  startBrowserAwait: function(url, title){
    return { body: function(){ return ''; }, url: String(url||'') };
  }
};
function getConfig(){ return { language: 'zh', translation: 'none' }; }
var source = {
  getVariable: function(){ return ''; },
  getKey: function(){ return baseUrl; },
  bookSourceUrl: baseUrl
};
function getArguments(vars, key) {
  if (vars == null || key == null) return '';
  var s = String(vars);
  var k = String(key);
  try {
    var o = JSON.parse(s);
    if (o && o[k] != null) return String(o[k]);
  } catch (e) {}
  var re = new RegExp('(?:^|[,;&\\s])' + k.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '=([^,;&\\s]*)');
  var m = s.match(re);
  if (m) { try { return decodeURIComponent(m[1]); } catch (e2) { return m[1]; } }
  return '';
}
if (typeof String.prototype.endsWith !== 'function') {
  String.prototype.endsWith = function(s) {
    s = String(s);
    return this.length >= s.length && this.substring(this.length - s.length) === s;
  };
}
if (typeof String.prototype.startsWith !== 'function') {
  String.prototype.startsWith = function(s) {
    s = String(s);
    return this.substring(0, s.length) === s;
  };
}
function cfCheck(html, targetUrl){ return String(html==null?'':html); }
1
''';

  /// Install Legado `jsLib` helpers for the active source (idempotent per text).
  void ensureJsLib(String jsLib) {
    final lib = jsLib.trim();
    if (lib.isEmpty || lib == _loadedJsLib) return;
    final rt = _runtime;
    if (rt == null) return;
    try {
      rt.evaluate(lib);
      _loadedJsLib = lib;
    } catch (e) {
      if (kDebugMode) debugPrint('[LegadoJs] jsLib failed: $e');
    }
  }

  static bool needsJs(String rule) {
    final r = rule.trim();
    if (r.isEmpty) return false;
    return r.startsWith('@js:') || r.contains('<js>') || r.contains('@js:');
  }

  static String? extractCode(String rule) {
    final r = rule.trim();
    if (r.isEmpty) return null;
    if (r.startsWith('@js:')) return r.substring(4).trim();
    final m = RegExp(r'<js>([\s\S]*?)</js>', caseSensitive: false).firstMatch(r);
    if (m != null) return (m.group(1) ?? '').trim();
    final idx = r.indexOf('@js:');
    if (idx >= 0) return r.substring(idx + 4).trim();
    return null;
  }

  /// 把 `java.getString('规则')` 在求值前替换成规则真正提取到的字符串。
  /// 这是对简单 JS 规则的兼容补丁；java.ajax 等同步网络仍不支持。
  String _expandJavaGetString(
    String code, {
    required String src,
    required String baseUrl,
    required String jsLib,
  }) {
    if (!code.contains('java.getString')) return code;
    final ruleSource = src.isEmpty ? '' : src;
    if (ruleSource.isEmpty) return code;
    try {
      return code.replaceAllMapped(
        RegExp(r"""java\.getString\(\s*(['"])([\s\S]*?)\1\s*\)"""),
        (m) {
          final rule = m.group(2) ?? '';
          String v = '';
          try {
            v = AnalyzeRule(
              content: ruleSource,
              baseUrl: baseUrl,
              jsLib: jsLib,
            ).getString(rule);
          } catch (_) {}
          return jsonEncode(v);
        },
      );
    } catch (_) {
      return code;
    }
  }

  String eval(
    String code, {
    String result = '',
    String baseUrl = '',
    String src = '',
    String jsLib = '',
    Map<String, dynamic> vars = const {},
    String sourceUrl = '',
    String sourceName = '',
    String sourceHeader = '',
    bool urlFallback = false,
  }) {
    if (jsLib.isNotEmpty) ensureJsLib(jsLib);
    final rt = _runtime;
    if (rt == null || code.isEmpty) return result;
    try {
      final ruleSource = src.isEmpty ? result : src;
      final expanded = _expandJavaGetString(
        code,
        src: ruleSource,
        baseUrl: baseUrl,
        jsLib: jsLib,
      );
      final varDecls = <String>[];
      for (final e in vars.entries) {
        if (e.key.isEmpty ||
            !RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$').hasMatch(e.key)) {
          continue;
        }
        if (const {'result', 'baseUrl', 'src', 'java', 'source'}.contains(e.key)) {
          continue;
        }
        varDecls.add('var ${e.key} = ${jsonEncode(e.value)};');
      }
      final prelude = '''
var result = ${jsonEncode(result)};
var baseUrl = ${jsonEncode(baseUrl)};
var src = ${jsonEncode(src.isEmpty ? result : src)};
${varDecls.join('\n')}
if (typeof java === 'undefined') { var java = {}; }
if (typeof globalThis.__vars === 'undefined') { globalThis.__vars = {}; }
java.getString = java.getString || function(x){ return String(x==null?'':x); };
java.ajax = java.ajax || function(){ return ''; };
java.put = function(k, v) { globalThis.__vars[String(k)] = v; return v; };
java.get = function(k) { var v = globalThis.__vars[String(k)]; return v == null ? '' : v; };
if (typeof cache === 'undefined') {
  var cache = {
    get: function(){ return ''; }, put: function(){},
    getFromMemory: function(){ return null; }, putMemory: function(){},
    delete: function(){}
  };
}
if (typeof cookie === 'undefined') {
  var cookie = {
    getCookie: function(){ return ''; }, setCookie: function(){},
    removeCookie: function(){}, getKey: function(){ return ''; }
  };
}
var source = {
  getVariable: function(k) {
    var v = globalThis.__vars[String(k)];
    return v == null ? '' : v;
  },
  getKey: function(){ return baseUrl; },
  bookSourceUrl: ${jsonEncode(sourceUrl.isEmpty ? baseUrl : sourceUrl)},
  bookSourceName: ${jsonEncode(sourceName)},
  header: ${jsonEncode(sourceHeader)}
};
''';
      final trimmedCode = expanded.trim();
      final singleExprStmt = RegExp(r'^([^;{}\n]+);\s*$').firstMatch(trimmedCode);
      final looksExpr = !trimmedCode.contains(';') &&
          !trimmedCode.contains('{') &&
          !RegExp(
            r'\b(var|let|const|function|return|if|for|while|class)\b',
          ).hasMatch(trimmedCode);
      final String wrapped;
      if (looksExpr) {
        wrapped = '''
(function(){
$prelude
return ($trimmedCode);
})()
''';
      } else if (singleExprStmt != null) {
        final expr = singleExprStmt.group(1)!.trim();
        wrapped = '''
(function(){
$prelude
return ($expr);
})()
''';
      } else {
        final fallbackReturn = urlFallback
            ? "return (typeof result === 'undefined' || result === null || result === '') ? (typeof url === 'undefined' || url === null ? '' : url) : result;"
            : "return (typeof result === 'undefined' || result === null) ? '' : result;";
        wrapped = '''
(function(){
$prelude
$trimmedCode
$fallbackReturn
})()
''';
      }
      final jsResult = rt.evaluate(wrapped);
      if (jsResult is Future) return result;
      return _stringify(jsResult);
    } catch (e) {
      if (kDebugMode) {
        final brief = code.length > 80 ? '${code.substring(0, 80)}…' : code;
        debugPrint('[LegadoJs] eval error: $e code=$brief');
      }
      return result;
    }
  }

  String? tryEvalRule(
    String rule, {
    required String input,
    required String baseUrl,
    String jsLib = '',
  }) {
    if (!needsJs(rule)) return null;
    final code = extractCode(rule);
    if (code == null || code.isEmpty) return null;
    return eval(
      code,
      result: input,
      baseUrl: baseUrl,
      src: input,
      jsLib: jsLib,
    );
  }

  List<dynamic> evalList(
    String code, {
    String result = '',
    String baseUrl = '',
    String src = '',
    String jsLib = '',
  }) {
    final out = eval(
      code,
      result: result,
      baseUrl: baseUrl,
      src: src,
      jsLib: jsLib,
    );
    if (out.isEmpty) return const [];
    try {
      final decoded = jsonDecode(out);
      if (decoded is List) return decoded;
      if (decoded is Map) return [decoded];
    } catch (_) {
      final lines = out
          .split(RegExp(r'[\r\n]+'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (lines.length > 1) return lines;
    }
    return [out];
  }

  String _stringify(dynamic raw) {
    if (raw == null) return '';
    if (raw is List || raw is Map) {
      try {
        return jsonEncode(raw);
      } catch (_) {}
    }
    final s = '$raw';
    if (s == '[object Object]' || s == 'undefined' || s == 'null') return '';
    return s;
  }

  void dispose() {
    try {
      _rt?.close();
    } catch (_) {}
    _rt = null;
    _loadedJsLib = '';
  }
}
