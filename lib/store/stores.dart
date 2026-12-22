import 'package:flutter/foundation.dart';

import '../core/models.dart';
import '../store/json_store.dart';

/// 源注册表：管哪些源存在、哪些开着。
class SourceRegistry extends ChangeNotifier {
  SourceRegistry._();

  static final SourceRegistry instance = SourceRegistry._();

  final _store = JsonStore('sources.json');
  final Set<String> _disabled = <String>{};
  bool _loaded = false;

  bool get loaded => _loaded;

  List<String> get disabledKeys => _disabled.toList();

  bool isEnabled(String key) => !_disabled.contains(key);

  Future<void> load() async {
    final rows = await _store.readList();
    _disabled
      ..clear()
      ..addAll(
        rows.map((e) => e['key'] as String? ?? '').where((e) => e.isNotEmpty),
      );
    _loaded = true;
    notifyListeners();
  }

  Future<void> setEnabled(String key, bool enabled) async {
    if (enabled) {
      _disabled.remove(key);
    } else {
      _disabled.add(key);
    }
    notifyListeners();
    await _store.writeList([
      for (final k in _disabled) {'key': k},
    ]);
  }
}

/// 书架：与源解耦，源失效了书架照样在。
class ShelfStore extends ChangeNotifier {
  ShelfStore._();

  static final ShelfStore instance = ShelfStore._();

  final _store = JsonStore('shelf.json');
  final List<ShelfItem> _items = [];
  bool _loaded = false;

  List<ShelfItem> get items => List.unmodifiable(_items);
  bool get loaded => _loaded;
  bool get isEmpty => _items.isEmpty;

  bool contains(String uid) => _items.any((e) => e.uid == uid);

  Future<void> load() async {
    final rows = await _store.readList();
    _items
      ..clear()
      ..addAll(rows.map(ShelfItem.fromJson));
    _loaded = true;
    notifyListeners();
  }

  Future<void> add(ShelfItem item) async {
    if (contains(item.uid)) return;
    _items.insert(0, item);
    notifyListeners();
    await _persist();
  }

  Future<void> remove(String uid) async {
    _items.removeWhere((e) => e.uid == uid);
    notifyListeners();
    await _persist();
  }

  Future<void> toggle(ShelfItem item) async {
    if (contains(item.uid)) {
      await remove(item.uid);
    } else {
      await add(item);
    }
  }

  /// 收藏（星标）。与「在书架上」是两件事：先上架，再可标星。
  Future<void> toggleFavorite(String uid) async {
    final i = _items.indexWhere((e) => e.uid == uid);
    if (i < 0) return;
    final old = _items[i];
    _items[i] = ShelfItem(
      sourceKey: old.sourceKey,
      id: old.id,
      title: old.title,
      cover: old.cover,
      author: old.author,
      addedAt: old.addedAt,
      lastChapter: old.lastChapter,
      favorite: !old.favorite,
    );
    notifyListeners();
    await _persist();
  }

  /// 批量设置收藏状态；只落盘一次，供 AI 书架整理使用。
  Future<void> setFavorites(Iterable<String> uids, bool favorite) async {
    final targets = uids.toSet();
    var changed = false;
    for (var i = 0; i < _items.length; i++) {
      final old = _items[i];
      if (!targets.contains(old.uid) || old.favorite == favorite) continue;
      _items[i] = ShelfItem(
        sourceKey: old.sourceKey,
        id: old.id,
        title: old.title,
        cover: old.cover,
        author: old.author,
        addedAt: old.addedAt,
        lastChapter: old.lastChapter,
        favorite: favorite,
      );
      changed = true;
    }
    if (!changed) return;
    notifyListeners();
    await _persist();
  }

  Future<void> setLastChapter(String uid, String chapterTitle) async {
    final i = _items.indexWhere((e) => e.uid == uid);
    if (i < 0) return;
    final old = _items[i];
    _items[i] = ShelfItem(
      sourceKey: old.sourceKey,
      id: old.id,
      title: old.title,
      cover: old.cover,
      author: old.author,
      addedAt: old.addedAt,
      lastChapter: chapterTitle,
      favorite: old.favorite,
    );
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    await _store.writeList([for (final e in _items) e.toJson()]);
  }
}

/// 阅读历史：同一作品只保留一条，按时间倒序，上限 300 条。
class HistoryStore extends ChangeNotifier {
  HistoryStore._();

  static final HistoryStore instance = HistoryStore._();

  static const _max = 300;

  final _store = JsonStore('history.json');
  final List<HistoryItem> _items = [];
  bool _loaded = false;

  List<HistoryItem> get items => List.unmodifiable(_items);
  bool get loaded => _loaded;
  bool get isEmpty => _items.isEmpty;

  Future<void> load() async {
    final rows = await _store.readList();
    _items
      ..clear()
      ..addAll(rows.map(HistoryItem.fromJson));
    _items.sort((a, b) => b.readAt.compareTo(a.readAt));
    _loaded = true;
    notifyListeners();
  }

  /// 记录一次阅读。同一作品会移到最前并更新时间。
  Future<void> record(HistoryItem item) async {
    _items.removeWhere((e) => e.uid == item.uid);
    _items.insert(0, item);
    if (_items.length > _max) _items.removeRange(_max, _items.length);
    notifyListeners();
    await _persist();
  }

  Future<void> remove(String uid) async {
    _items.removeWhere((e) => e.uid == uid);
    notifyListeners();
    await _persist();
  }

  /// 批量删除历史记录，只落盘一次。
  Future<void> removeMany(Iterable<String> uids) async {
    final set = uids.toSet();
    if (set.isEmpty) return;
    _items.removeWhere((e) => set.contains(e.uid));
    notifyListeners();
    await _persist();
  }

  Future<void> clear() async {
    _items.clear();
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    await _store.writeList([for (final e in _items) e.toJson()]);
  }
}

/// 搜索页偏好：搜索范围（我的书库/在线/聚合搜索）、勾选的源、搜索历史。
class SearchPrefsStore extends ChangeNotifier {
  SearchPrefsStore._();

  static final SearchPrefsStore instance = SearchPrefsStore._();

  final _store = JsonStore('search_prefs.json');

  String _scope = 'aggregate';
  String _mediaType = 'all'; // all | comic | novel
  SearchScope _searchScope = SearchScope.all;
  bool _selectionInitialized = false;
  final Set<String> _sources = <String>{};
  final List<String> _history = <String>[];
  bool _loaded = false;

  bool get loaded => _loaded;
  String get scope => _scope;
  String get mediaType => _mediaType;

  /// 在线搜索使用的字段范围（全字段/综合/作品/作者/标签/角色）。
  SearchScope get searchScope => _searchScope;

  /// 用户是否已经有过一次明确的源选择（没有的话首次进页面默认全选）。
  bool get selectionInitialized => _selectionInitialized;
  Set<String> get selectedSources => Set.unmodifiable(_sources);
  List<String> get history => List.unmodifiable(_history);

  Future<void> load() async {
    final rows = await _store.readList();
    if (rows.isNotEmpty) {
      final r = rows.first;
      _scope = (r['scope'] as String?) ?? 'aggregate';
      _mediaType = (r['mediaType'] as String?) ?? 'all';
      _searchScope = SearchScope.fromName(r['searchScope'] as String?);
      _selectionInitialized = r['selectionInitialized'] == true;
      _sources
        ..clear()
        ..addAll(((r['sources'] as List?) ?? const []).map((e) => '$e'));
      _history
        ..clear()
        ..addAll(((r['history'] as List?) ?? const []).map((e) => '$e'));
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _persist() => _store.writeList([
    {
      'scope': _scope,
      'mediaType': _mediaType,
      'searchScope': _searchScope.name,
      'selectionInitialized': _selectionInitialized,
      'sources': _sources.toList(),
      'history': _history,
    },
  ]);

  Future<void> setMediaType(String type) async {
    if (_mediaType == type) return;
    _mediaType = type;
    notifyListeners();
    await _persist();
  }

  Future<void> setScope(String scope) async {
    if (_scope == scope) return;
    _scope = scope;
    notifyListeners();
    await _persist();
  }

  Future<void> setSearchScope(SearchScope scope) async {
    if (_searchScope == scope) return;
    _searchScope = scope;
    notifyListeners();
    await _persist();
  }

  Future<void> setSelectedSources(Set<String> keys) async {
    _selectionInitialized = true;
    _sources
      ..clear()
      ..addAll(keys);
    notifyListeners();
    await _persist();
  }

  Future<void> toggleSource(String key) async {
    _selectionInitialized = true;
    if (!_sources.remove(key)) _sources.add(key);
    notifyListeners();
    await _persist();
  }

  Future<void> addHistory(String keyword) async {
    final k = keyword.trim();
    if (k.isEmpty) return;
    _history.remove(k);
    _history.insert(0, k);
    if (_history.length > 30) _history.removeRange(30, _history.length);
    notifyListeners();
    await _persist();
  }

  Future<void> removeHistory(String keyword) async {
    _history.remove(keyword);
    notifyListeners();
    await _persist();
  }

  Future<void> clearHistory() async {
    _history.clear();
    notifyListeners();
    await _persist();
  }
}

/// 阅读器偏好：漫画阅读模式、点击翻页、边距、减光等。对应「阅读中」设置页。
class ReaderPrefsStore extends ChangeNotifier {
  ReaderPrefsStore._();

  static final ReaderPrefsStore instance = ReaderPrefsStore._();

  final _store = JsonStore('reader_prefs.json');
  bool _loaded = false;

  String _comicMode = 'continuous'; // continuous | paged
  bool _clickTurn = true;
  bool _pageAnimation = true;
  double _marginPct = 0;
  bool _nightDim = false;
  bool _showStatusBar = true;
  double _brightness = 1.0;
  double _autoSpeed = 5.0;

  bool get loaded => _loaded;
  String get comicMode => _comicMode;
  bool get clickTurn => _clickTurn;
  bool get pageAnimation => _pageAnimation;
  double get marginPct => _marginPct;
  bool get nightDim => _nightDim;
  bool get showStatusBar => _showStatusBar;
  double get brightness => _brightness;
  double get autoSpeed => _autoSpeed;

  Future<void> load() async {
    final rows = await _store.readList();
    if (rows.isNotEmpty) {
      final r = rows.first;
      _comicMode = (r['comicMode'] as String?) ?? 'continuous';
      _clickTurn = r['clickTurn'] != false;
      _pageAnimation = r['pageAnimation'] != false;
      _marginPct = ((r['marginPct'] as num?)?.toDouble() ?? 0)
          .clamp(0, 30)
          .toDouble();
      _nightDim = r['nightDim'] == true;
      _showStatusBar = r['showStatusBar'] != false;
      _brightness = ((r['brightness'] as num?)?.toDouble() ?? 1.0)
          .clamp(0.1, 1.0)
          .toDouble();
      _autoSpeed = ((r['autoSpeed'] as num?)?.toDouble() ?? 5.0)
          .clamp(1.0, 10.0)
          .toDouble();
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _persist() => _store.writeList([
    {
      'comicMode': _comicMode,
      'clickTurn': _clickTurn,
      'pageAnimation': _pageAnimation,
      'marginPct': _marginPct,
      'nightDim': _nightDim,
      'showStatusBar': _showStatusBar,
      'brightness': _brightness,
      'autoSpeed': _autoSpeed,
    },
  ]);

  Future<void> setComicMode(String v) async {
    _comicMode = v;
    notifyListeners();
    await _persist();
  }

  Future<void> setClickTurn(bool v) async {
    _clickTurn = v;
    notifyListeners();
    await _persist();
  }

  Future<void> setPageAnimation(bool v) async {
    _pageAnimation = v;
    notifyListeners();
    await _persist();
  }

  Future<void> setMarginPct(double v) async {
    _marginPct = v.clamp(0, 30).toDouble();
    notifyListeners();
    await _persist();
  }

  Future<void> setNightDim(bool v) async {
    _nightDim = v;
    notifyListeners();
    await _persist();
  }

  Future<void> setShowStatusBar(bool v) async {
    _showStatusBar = v;
    notifyListeners();
    await _persist();
  }

  Future<void> setBrightness(double v) async {
    final next = v.clamp(0.1, 1.0).toDouble();
    if ((_brightness - next).abs() < 0.001) return;
    _brightness = next;
    notifyListeners();
    await _persist();
  }

  Future<void> setAutoSpeed(double v) async {
    final next = v.clamp(1.0, 10.0).toDouble();
    if ((_autoSpeed - next).abs() < 0.001) return;
    _autoSpeed = next;
    notifyListeners();
    await _persist();
  }
}
