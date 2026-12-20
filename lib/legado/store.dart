import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/net_config.dart';
import '../store/json_store.dart';
import 'model/book_source.dart';

class LegadoRecord {
  LegadoRecord({
    required this.id,
    required this.source,
    required this.raw,
    this.enabled = true,
  });

  final String id;
  final BookSource source;
  final Map<String, dynamic> raw;
  bool enabled;
}

class LegadoImportResult {
  const LegadoImportResult({
    required this.addedIds,
    required this.updatedIds,
    required this.skipped,
  });

  final List<String> addedIds;
  final List<String> updatedIds;
  final int skipped;

  int get added => addedIds.length;
  int get updated => updatedIds.length;
}

/// Legado（阅读 3.0）书源库：导入 JSON、持久化、启用/删除。
class LegadoSourceStore extends ChangeNotifier {
  LegadoSourceStore._();

  static final LegadoSourceStore instance = LegadoSourceStore._();

  final _store = JsonStore('legado_sources.json');
  final List<LegadoRecord> _items = [];
  bool _loaded = false;

  bool get loaded => _loaded;
  List<LegadoRecord> get items => List.unmodifiable(_items);

  Future<void> load() async {
    final rows = await _store.readList();
    _items.clear();
    for (final r in rows) {
      try {
        final rawMap = r['source'];
        if (rawMap is! Map) continue;
        final raw = Map<String, dynamic>.from(rawMap);
        final s = BookSource.fromLegadoJson(raw);
        _items.add(LegadoRecord(
          id: (r['id'] as String?) ?? makeId(s),
          source: s,
          enabled: r['enabled'] != false,
          raw: raw,
        ));
      } catch (_) {
        // 跳过坏记录，不影响其它书源
      }
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _persist() async {
    await _store.writeList([
      for (final e in _items)
        {
          'id': e.id,
          'enabled': e.enabled,
          'source': e.raw,
        }
    ]);
  }

  static String makeId(BookSource s) {
    final key = '${s.bookSourceUrl}\n${s.bookSourceName}';
    var hash = 0x811c9dc5;
    for (final unit in key.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return 'legado_${hash.toRadixString(16).padLeft(8, '0')}';
  }

  Future<LegadoImportResult> importText(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) throw Exception('内容为空');

    dynamic root;
    try {
      root = jsonDecode(trimmed);
    } catch (_) {
      throw Exception('不是有效的 JSON');
    }

    final maps = <Map<String, dynamic>>[];
    var skipped = 0;
    void addMap(dynamic e) {
      if (e is Map) {
        maps.add(Map<String, dynamic>.from(e));
      } else {
        skipped++;
      }
    }

    if (root is List) {
      for (final e in root) {
        addMap(e);
      }
    } else if (root is Map) {
      if (root['data'] is List) {
        for (final e in root['data']) {
          addMap(e);
        }
      } else if (root['bookSourceUrl'] != null ||
          root['bookSourceName'] != null) {
        addMap(root);
      } else {
        for (final v in root.values) {
          addMap(v);
        }
      }
    } else {
      skipped++;
    }

    final addedIds = <String>[];
    final updatedIds = <String>[];
    for (final raw in maps) {
      BookSource s;
      try {
        s = BookSource.fromLegadoJson(raw);
      } catch (_) {
        skipped++;
        continue;
      }
      if (s.bookSourceName.isEmpty && s.bookSourceUrl.isEmpty) {
        skipped++;
        continue;
      }
      if (s.bookSourceUrl.isEmpty) {
        s.bookSourceUrl = 'local://${s.bookSourceName}';
      }
      final id = makeId(s);
      final i = _items.indexWhere((e) => e.id == id);
      if (i >= 0) {
        _items[i] = LegadoRecord(
          id: id,
          source: s,
          raw: raw,
          enabled: _items[i].enabled,
        );
        updatedIds.add(id);
      } else {
        _items.add(LegadoRecord(id: id, source: s, raw: raw));
        addedIds.add(id);
      }
    }
    notifyListeners();
    await _persist();
    return LegadoImportResult(
      addedIds: addedIds,
      updatedIds: updatedIds,
      skipped: skipped,
    );
  }

  Future<LegadoImportResult> importUrl(String url) async {
    final client = NetConfig.instance.createClient();
    try {
      final res = await client.get(
        Uri.parse(url.trim()),
        headers: const {
          'User-Agent':
              'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) '
                  'Chrome/120.0.0.0 Mobile Safari/537.36',
          'Accept': 'application/json,text/plain,*/*',
        },
      ).timeout(NetConfig.instance.timeout);
      if (res.statusCode >= 400) {
        throw Exception('HTTP ${res.statusCode}');
      }
      return await importText(utf8.decode(res.bodyBytes, allowMalformed: true));
    } finally {
      client.close();
    }
  }

  /// 依次导入多个地址（例如整套书源仓库的各个文件）。
  Future<LegadoImportResult> importUrls(
    List<String> urls, {
    void Function(int done, int total)? onProgress,
  }) async {
    final added = <String>[];
    final updated = <String>[];
    var skipped = 0;
    Object? error;
    for (var i = 0; i < urls.length; i++) {
      try {
        final r = await importUrl(urls[i]);
        added.addAll(r.addedIds);
        updated.addAll(r.updatedIds);
        skipped += r.skipped;
      } catch (e) {
        error = e;
      }
      onProgress?.call(i + 1, urls.length);
    }
    if (added.isEmpty && updated.isEmpty && error != null) {
      throw Exception('导入失败：$error');
    }
    return LegadoImportResult(
      addedIds: added,
      updatedIds: updated,
      skipped: skipped,
    );
  }

  Future<void> remove(String id) async {
    _items.removeWhere((e) => e.id == id);
    notifyListeners();
    await _persist();
  }

  Future<void> setEnabled(String id, bool enabled) async {
    final i = _items.indexWhere((e) => e.id == id);
    if (i < 0) return;
    _items[i].enabled = enabled;
    notifyListeners();
    await _persist();
  }
}
