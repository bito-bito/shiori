import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_qjs/flutter_qjs.dart';

import '../core/models.dart';
import '../core/source.dart';
import '../sources/repo.dart';
import 'js_bridge.dart';
import 'js_prelude.dart';

/// 一个 Venera 格式的 JS 源。
///
/// 装载方式与 Venera 相同：把整份源码包进 IIFE，用正则取出
/// `class X extends ComicSource` 的类名，`new` 出实例挂在 globalThis 上。
///
/// 引擎是懒创建的——启动时不占资源，第一次搜索才初始化。
class JsSource implements Source {
  JsSource({
    required this.key,
    required this.displayName,
    required this.script,
    this.version = '0',
  });

  @override
  final String key;

  final String displayName;
  String script;
  final String version;

  @override
  String get name => displayName;

  @override
  MediaType get type => MediaType.comic;

  @override
  String get language => '自定义';

  @override
  bool get builtin => false;

  @override
  bool get searchable => true;

  FlutterQjs? _engine;
  JsBridge? _bridge;
  Future<void>? _booting;
  List<String> _searchOptions = const [];

  static final _classRe = RegExp(r'class\s+(\w+)\s+extends\s+ComicSource');

  Future<void> _ensure() {
    return _booting ??= _boot();
  }

  Future<void> _boot() async {
    if (script.isEmpty) {
      script = await SourceRepos.instance.scriptOf(key) ?? '';
    }
    if (script.isEmpty) {
      final path = await SourceRepos.instance.scriptPath(key);
      throw SourceException('脚本缺失（$path）');
    }
    final m = _classRe.firstMatch(script);
    if (m == null) {
      throw SourceException('不是有效的 Venera 源（找不到 extends ComicSource）');
    }
    final className = m.group(1)!;

    final engine = FlutterQjs(
      stackSize: 2 * 1024 * 1024,
      memoryLimit: 128 * 1024 * 1024,
      timeout: 30000, // 毫秒：单次求值超过 30 秒中断，防止坏源卡死 UI
      hostPromiseRejectionHandler: (e) => debugPrint('[js:$key] 未处理的 Promise 异常: $e'),
    );
    engine.dispatch();
    engine.evaluate(kJsPrelude);

    final bridge = JsBridge(sourceKey: key);
    final setter = engine.evaluate('(f) => { globalThis.__native = f; return 1; }');
    if (setter is JSInvokable) {
      setter.invoke([bridge.call]);
    } else {
      throw SourceException('引擎注入失败');
    }

    // 与 Venera 相同的装载姿势
    engine.evaluate('''
globalThis.__src = (() => {
$script
; return new $className();
}).call();
''');

    // 1) 先把 settings 默认值灌进桥接层，否则源里的 loadSetting 全是 undefined
    try {
      bridge.seedSettings(engine.evaluate('globalThis.__src.settings'));
    } catch (e) {
      debugPrint('[js:$key] 读取 settings 失败: $e');
    }

    // 2) 调用源自己的 init（可能是 async，比如刷新可用域名）
    try {
      final initRes = engine.evaluate(
          'globalThis.__src.init ? globalThis.__src.init() : 0');
      if (initRes is Future) await initRes;
    } catch (e) {
      debugPrint('[js:$key] init 失败: $e');
    }

    // 3) 记下搜索选项的默认值：源普遍直接读 options[0]，传空数组会拿出 undefined
    try {
      final opts = engine.evaluate('''(() => {
        const s = globalThis.__src.search;
        if (!s || !s.optionList) return [];
        return s.optionList.map(g => {
          if (g.default !== undefined && g.default !== null) return String(g.default);
          const first = (g.options && g.options[0]) || "";
          return String(first).split("-")[0];
        });
      })()''');
      if (opts is List) {
        _searchOptions = opts.map((e) => '$e').toList();
      }
    } catch (e) {
      debugPrint('[js:$key] 读取搜索选项失败: $e');
    }

    _engine = engine;
    _bridge = bridge;
  }

  Future<dynamic> _call(String fnPath, List<dynamic> args) async {
    await _ensure();
    final engine = _engine!;
    // 以正确的接收者调用：Venera 源里的 load/loadInfo 有时是普通函数，
    // 依赖 this 指向所在的 search / comic 对象。用 .apply(null, ...) 会把 this 丢掉。
    final dot = fnPath.lastIndexOf('.');
    final receiver = dot > 0 ? fnPath.substring(0, dot) : 'null';
    final method = dot > 0 ? fnPath.substring(dot + 1) : fnPath;
    try {
      engine.evaluate('globalThis.__a = ${jsonEncode(args)};');
      final r = engine.evaluate('$receiver.$method.apply($receiver, globalThis.__a)');
      if (r is Future) return await r;
      return r;
    } on JSError catch (e) {
      throw SourceException('源执行出错（$fnPath）：${e.message}');
    } catch (e) {
      throw SourceException('源执行出错（$fnPath）：$e');
    }
  }

  Future<dynamic> _get(String prop) async {
    await _ensure();
    try {
      return _engine!.evaluate('globalThis.__src.$prop');
    } catch (_) {
      return null;
    }
  }

  /// 源自己声明的元信息（name / version），供「源」页面展示。
  Future<String?> declaredName() async => (await _get('name'))?.toString();

  @override
  Future<List<SearchItem>> search(String keyword, {int page = 1}) async {
    final res = await _call(
        'globalThis.__src.search.load', [keyword, _searchOptions, page]);
    final map = _asMap(res);
    final comics = (map?['comics'] as List?) ?? const [];
    return comics.map((e) {
      final c = _asMap(e) ?? const {};
      return SearchItem(
        sourceKey: key,
        id: '${c['id'] ?? ''}',
        title: '${c['title'] ?? ''}',
        cover: c['cover']?.toString(),
        author: c['author']?.toString(),
        description: c['description']?.toString(),
        tags: ((c['tags'] as List?) ?? const []).map((t) => '$t').toList(),
      );
    }).where((e) => e.id.isNotEmpty).toList();
  }

  @override
  Future<WorkDetail> loadDetail(String id) async {
    final res = await _call('globalThis.__src.comic.loadInfo', [id]);
    final map = _asMap(res);
    if (map == null) throw SourceException('没有拿到详情');

    final chaptersRaw = map['chapters'];
    final chapters = <ChapterInfo>[];
    if (chaptersRaw is Map) {
      var auto = 1.0;
      for (final e in chaptersRaw.entries) {
        final title = '${e.value}';
        final idx = _parseIndex(title) ?? auto;
        auto = idx + 1;
        chapters.add(ChapterInfo(id: '${e.key}', title: title, index: idx));
      }
    }
    chapters.sort((a, b) => a.index.compareTo(b.index));

    return WorkDetail(
      sourceKey: key,
      id: id,
      title: '${map['title'] ?? ''}',
      cover: map['cover']?.toString(),
      author: map['subtitle']?.toString() ?? map['author']?.toString(),
      description: map['description']?.toString(),
      tags: _flattenTags(map['tags']),
      chapters: chapters,
    );
  }

  @override
  Future<ChapterContent> loadChapter(String detailId, String chapterId) async {
    final res = await _call('globalThis.__src.comic.loadEp', [detailId, chapterId]);
    final map = _asMap(res);
    final images = ((map?['images'] as List?) ?? const []).map((e) => '$e').toList();
    return ComicContent(images);
  }

  /// 给图片加载用的额外配置（headers / referer 之类）。
  Future<Map<String, dynamic>?> imageConfig(String url, String comicId, String epId) async {
    try {
      final r = await _call('globalThis.__src.comic.onImageLoad', [url, comicId, epId]);
      return _asMap(r);
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic>? _asMap(dynamic v) {
    if (v == null) return null;
    if (v is Map) return v.map((k, val) => MapEntry('$k', val));
    return null;
  }

  List<String> _flattenTags(dynamic raw) {
    final out = <String>[];
    if (raw is Map) {
      for (final v in raw.values) {
        if (v is List) {
          out.addAll(v.map((e) => '$e'));
        }
      }
    } else if (raw is List) {
      out.addAll(raw.map((e) => '$e'));
    }
    return out;
  }

  double? _parseIndex(String title) {
    final m = RegExp(r'第\s*(\d+(?:\.\d+)?)\s*[话話章集回]').firstMatch(title);
    if (m != null) return double.tryParse(m.group(1)!);
    final m2 = RegExp(r'^\s*(\d+(?:\.\d+)?)').firstMatch(title);
    if (m2 != null) return double.tryParse(m2.group(1)!);
    return null;
  }

  Future<void> dispose() async {
    try {
      _engine?.port.close();
      _engine?.close();
    } catch (_) {}
    _bridge?.dispose();
    _engine = null;
    _bridge = null;
    _booting = null;
  }
}
