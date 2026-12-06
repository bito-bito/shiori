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
      ..addAll(rows.map((e) => e['key'] as String? ?? '').where((e) => e.isNotEmpty));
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
    await _store.writeList([for (final k in _disabled) {'key': k}]);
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

  Future<void> _persist() async {
    await _store.writeList([for (final e in _items) e.toJson()]);
  }
}
