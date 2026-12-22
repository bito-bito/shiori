import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_qjs/flutter_qjs.dart';

import '../core/models.dart';
import '../core/search_contains.dart';
import '../core/source.dart';
import '../sources/repo.dart';
import '../store/jm_domain_store.dart';
import 'jm_domains.dart';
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
  List<String> _searchDefaults = const [];
  List<SourceSearchOption> _searchOptionGroups = const [];
  bool _hasOnImageLoad = false;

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

    // 2.5) 禁漫线路自动选择：源自带域名刷新 + App 兜底线路一起探活。
    // 只对禁漫做，其它源的 apiDomains 结构不一定存在。
    if (key == 'jm') {
      await _autoSelectJmDomain(engine, bridge);
    }

    // 3) 解析源自己的搜索选项：既保留默认值，也把选项标签交给站内搜索页。
    try {
      final opts = engine.evaluate('''(() => {
        const s = globalThis.__src.search;
        if (!s || !Array.isArray(s.optionList)) return [];
        return s.optionList.map(g => {
          const options = Array.isArray(g.options) ? g.options.map(o => {
            if (typeof o === 'string') {
              const i = o.indexOf('-');
              if (i >= 0) return { value: o.substring(0, i), label: o.substring(i + 1) };
              return { value: o, label: o };
            }
            if (o && typeof o === 'object') {
              const v = (o.value === undefined || o.value === null) ? o : o.value;
              const l = (o.label === undefined || o.label === null) ? v : o.label;
              return { value: String(v), label: String(l) };
            }
            return { value: String(o), label: String(o) };
          }) : [];
          let def = g.default;
          if (def === undefined || def === null) {
            def = options.length ? options[0].value : '';
          }
          return {
            label: (g.label === undefined || g.label === null) ? '' : String(g.label),
            type: (g.type === undefined || g.type === null) ? 'select' : String(g.type),
            options: options,
            defaultValue: String(def)
          };
        });
      })()''');
      if (opts is List) {
        final groups = <SourceSearchOption>[];
        for (final rawGroup in opts) {
          final g = _asMap(rawGroup);
          if (g == null) continue;
          final values = <SourceSearchOptionValue>[];
          final rawOptions = g['options'];
          if (rawOptions is List) {
            for (final rawOption in rawOptions) {
              final o = _asMap(rawOption);
              if (o == null) continue;
              final value = '${o['value'] ?? ''}';
              final label = '${o['label'] ?? value}';
              if (value.isNotEmpty) {
                values.add(SourceSearchOptionValue(value, label));
              }
            }
          }
          var def = '${g['defaultValue'] ?? ''}';
          if (values.isNotEmpty && !values.any((v) => v.value == def)) {
            def = values.first.value;
          }
          groups.add(SourceSearchOption(
            label: '${g['label'] ?? ''}',
            type: '${g['type'] ?? 'select'}',
            values: values,
            defaultValue: def,
          ));
        }
        _searchOptionGroups = groups;
        _searchDefaults = [for (final g in groups) g.defaultValue];
      }
    } catch (e) {
      debugPrint('[js:$key] 读取搜索选项失败: $e');
    }

    // 4) 有没有声明图片加载配置（请求头 / 图片还原脚本）。
    try {
      _hasOnImageLoad = engine.evaluate('''(() => {
        const c = globalThis.__src && globalThis.__src.comic;
        return !!(c && typeof c.onImageLoad === 'function');
      })()''') == true;
    } catch (_) {
      _hasOnImageLoad = false;
    }

    _engine = engine;
    _bridge = bridge;
  }

  /// 禁漫线路自动选择。
  ///
  /// 源自带的线路表刷新在部分国内网络会失败，且默认线路可能超时；
  /// 这里把源返回的线路和 App 内置的当前线路一起匿名探活，选一条通的。
  /// 选中线路会写回源设置和本地存储，下次启动优先复用它。
  Future<void> _autoSelectJmDomain(
    FlutterQjs engine,
    JsBridge bridge,
  ) async {
    try {
      final raw = engine.evaluate('''(() => {
        const c = globalThis.__src && globalThis.__src.constructor;
        const list = c && Array.isArray(c.apiDomains) ? c.apiDomains : [];
        return JSON.stringify(list.map(x => String(x)));
      })()''');
      var sourceDomains = <String>[];
      if (raw is String && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          sourceDomains = decoded.map((e) => '$e').toList();
        }
      }
      final domains = mergeJmDomains(sourceDomains);
      if (domains.isEmpty) return;

      await JmDomainStore.instance.load();
      final saved = JmDomainStore.instance.host;
      final preferred =
          (saved != null && domains.contains(saved)) ? saved : domains.first;
      final selected = await selectJmWorkingDomain(
        domains,
        preferred: preferred,
      );
      if (selected == null) {
        debugPrint('[js:$key] 禁漫线路全部探活失败，保持源设置');
        return;
      }
      final index = domains.indexOf(selected);
      engine.evaluate('''(() => {
        const c = globalThis.__src && globalThis.__src.constructor;
        if (c) c.apiDomains = ${jsonEncode(domains)};
      })()''');
      bridge.setSetting('apiDomain', '${index + 1}');
      await JmDomainStore.instance.setHost(selected);
      debugPrint('[js:$key] 自动选择禁漫线路 ${index + 1}: $selected');
    } catch (e) {
      debugPrint('[js:$key] 自动选择禁漫线路失败: $e');
    }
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
  bool get supportsSearchScope => key == 'jm';

  @override
  Future<SearchPageResult> searchPageScoped(
    String keyword, {
    int page = 1,
    List<String>? options,
    SearchScope scope = SearchScope.all,
  }) async {
    if (key != 'jm') return searchPage(keyword, page: page, options: options);
    if (scope == SearchScope.all) {
      return _searchAllFields(keyword, page: page, options: options);
    }
    if (scope == SearchScope.author) {
      return _searchAuthorWithContains(
        keyword,
        page: page,
        options: options,
      );
    }
    return _searchScopeRaw(scope, keyword, page: page, options: options);
  }

  Future<SearchPageResult> _searchScopeRaw(
    SearchScope scope,
    String keyword, {
    int page = 1,
    List<String>? options,
  }) async {
    await _ensure();
    final bridge = _bridge;
    if (bridge == null) return searchPage(keyword, page: page, options: options);
    bridge.searchScope = scope;
    try {
      return await searchPage(keyword, page: page, options: options);
    } finally {
      bridge.searchScope = SearchScope.all;
    }
  }

  /// 禁漫全字段搜索：同一页依次查询综合/作品/作者/标签/角色，合并去重。
  ///
  /// 作者字段额外做一次“短前缀 + 作者名包含过滤”，补上禁漫把 Kawa 当成
  /// 精确作者时漏掉的 KawaGawa 这类复合作者名。
  ///
  /// 源引擎的 `globalThis.__a` 和桥接的搜索范围都是共享状态，因此这里必须
  /// 顺序执行；并发调用会让不同范围的参数互相覆盖。
  Future<SearchPageResult> _searchAllFields(
    String keyword, {
    int page = 1,
    List<String>? options,
  }) async {
    final results = <SearchPageResult>[];
    Object? firstError;
    for (final field in SearchScope.fieldScopes) {
      try {
        if (field == SearchScope.author) {
          results.add(await _searchAuthorWithContains(
            keyword,
            page: page,
            options: options,
          ));
        } else {
          results.add(await _searchScopeRaw(
            field,
            keyword,
            page: page,
            options: options,
          ));
        }
      } catch (e) {
        firstError ??= e;
      }
    }
    if (results.isEmpty) {
      final error = firstError;
      if (error is SourceException) throw error;
      throw SourceException('搜索失败：$error');
    }
    return mergeSearchResults(results);
  }

  /// 作者字段：先按原词查；如果原词正好命中作者名，再拿 3 字符前缀补查
  /// 一次，并按作者名包含原词做本地过滤。
  Future<SearchPageResult> _searchAuthorWithContains(
    String keyword, {
    int page = 1,
    List<String>? options,
  }) async {
    final direct = await _searchScopeRaw(
      SearchScope.author,
      keyword,
      page: page,
      options: options,
    );
    final prefix = authorContainsPrefix(keyword);
    if (prefix == null ||
        !directAuthorHasExactMatch(keyword, direct.items)) {
      return direct;
    }
    try {
      final candidates = await _searchScopeRaw(
        SearchScope.author,
        prefix,
        page: page,
        options: options,
      );
      final matches = filterAuthorContains(candidates.items, keyword);
      return mergeSearchResults([
        direct,
        SearchPageResult(items: matches, maxPage: candidates.maxPage),
      ]);
    } catch (_) {
      // 补查失败不影响直接作者结果。
      return direct;
    }
  }

  @override
  Future<List<SourceSearchOption>> searchOptions() async {
    await _ensure();
    return _searchOptionGroups;
  }

  @override
  Future<List<SearchItem>> search(String keyword, {int page = 1}) async {
    final result = await searchPage(keyword, page: page);
    return result.items;
  }

  @override
  Future<SearchPageResult> searchPage(
    String keyword, {
    int page = 1,
    List<String>? options,
  }) async {
    final opts = options ?? _searchDefaults;
    final res = await _call(
      'globalThis.__src.search.load',
      [keyword, opts, page],
    );
    final map = _asMap(res);
    final rawComics = map?['comics'] ?? (res is List ? res : null);
    final comics = (rawComics as List?) ?? const [];
    final items = <SearchItem>[];
    for (final e in comics) {
      final c = _asMap(e) ?? const {};
      final id = '${c['id'] ?? ''}';
      if (id.isEmpty) continue;
      items.add(SearchItem(
        sourceKey: key,
        id: id,
        title: '${c['title'] ?? ''}',
        cover: c['cover']?.toString(),
        author: (c['subTitle'] ?? c['subtitle'] ?? c['author'])?.toString(),
        description: c['description']?.toString(),
        tags: _flattenTags(c['tags']),
      ));
    }
    int? maxPage;
    final rawMax = map?['maxPage'];
    if (rawMax is num) {
      maxPage = rawMax.ceil();
    } else if (rawMax is String) {
      maxPage = int.tryParse(rawMax);
    }
    return SearchPageResult(items: items, maxPage: maxPage);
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

    final tagGroups = _tagGroups(map['tags'], map);
    var author = map['subtitle']?.toString() ?? map['author']?.toString();
    if (author == null || author.isEmpty) {
      for (final group in tagGroups) {
        if (group.key.toLowerCase() == 'author' && group.values.isNotEmpty) {
          author = group.values.first;
          break;
        }
      }
    }
    return WorkDetail(
      sourceKey: key,
      id: id,
      title: '${map['title'] ?? ''}',
      cover: map['cover']?.toString(),
      author: author,
      description: map['description']?.toString(),
      tags: _flattenTags(map['tags']),
      tagGroups: tagGroups,
      chapters: chapters,
    );
  }

  @override
  Future<ChapterContent> loadChapter(String detailId, String chapterId) async {
    final res = await _call('globalThis.__src.comic.loadEp', [detailId, chapterId]);
    final map = _asMap(res);
    final images = ((map?['images'] as List?) ?? const []).map((e) => '$e').toList();
    if (!_hasOnImageLoad) {
      return ComicContent(images);
    }
    final imageConfigs = <ComicImageConfig>[];
    for (final url in images) {
      final cfg = await imageConfig(url, detailId, chapterId);
      imageConfigs.add(_parseImageConfig(cfg, url));
    }
    return ComicContent(images, imageConfigs: imageConfigs);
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

  ComicImageConfig _parseImageConfig(
    Map<String, dynamic>? cfg,
    String originalUrl,
  ) {
    if (cfg == null) return const ComicImageConfig();

    final headers = <String, String>{};
    final rawHeaders = cfg['headers'];
    if (rawHeaders is Map) {
      for (final entry in rawHeaders.entries) {
        final value = entry.value;
        if (value != null) headers['${entry.key}'] = '$value';
      }
    }

    String? overrideUrl;
    final rawUrl = cfg['url']?.toString().trim();
    if (rawUrl != null && rawUrl.isNotEmpty && rawUrl != originalUrl) {
      final parsed = Uri.tryParse(rawUrl);
      if (parsed == null || parsed.hasScheme) {
        overrideUrl = rawUrl;
      } else {
        final base = Uri.tryParse(originalUrl);
        overrideUrl = base?.resolve(rawUrl).toString() ?? rawUrl;
      }
    }

    var scrambleBlocks = 0;
    final modifyImage = cfg['modifyImage'];
    if (modifyImage is String && modifyImage.contains('fillImageRangeAt')) {
      final match = RegExp(r'const\s+num\s*=\s*(\d+)').firstMatch(modifyImage);
      final value = match == null ? null : int.tryParse(match.group(1)!);
      if (value != null && value > 1) scrambleBlocks = value;
    }

    return ComicImageConfig(
      url: overrideUrl,
      headers: headers,
      scrambleBlocks: scrambleBlocks,
    );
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
        out.addAll(_stringList(v));
      }
    } else {
      out.addAll(_stringList(raw));
    }
    return out;
  }

  List<TagGroup> _tagGroups(dynamic raw, Map<String, dynamic> map) {
    final groups = <TagGroup>[];
    if (raw is Map) {
      for (final entry in raw.entries) {
        final values = _stringList(entry.value);
        if (values.isNotEmpty) {
          groups.add(TagGroup(key: '${entry.key}', values: values));
        }
      }
    } else if (raw is List) {
      final values = _stringList(raw);
      if (values.isNotEmpty) {
        groups.add(TagGroup(key: 'Tag', values: values));
      }
    }
    final update = map['updateTime'];
    if (update != null) {
      final value = '$update'.trim();
      final hasUpdate = groups.any((g) {
        final key = g.key.toLowerCase();
        return key == 'update' || key == 'updatetime';
      });
      if (value.isNotEmpty && !hasUpdate) {
        groups.add(TagGroup(key: 'Update', values: [value]));
      }
    }
    return groups;
  }

  List<String> _stringList(dynamic raw) {
    if (raw is List) {
      final out = <String>[];
      for (final item in raw) {
        final text = '$item'.trim();
        if (text.isNotEmpty) out.add(text);
      }
      return out;
    }
    if (raw == null) return const [];
    final text = '$raw'.trim();
    return text.isEmpty ? const [] : [text];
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
