import 'package:flutter/foundation.dart';

import 'json_store.dart';

/// 记住上一次自动选中的禁漫 API 线路，减少下次启动的探活时间。
class JmDomainStore extends ChangeNotifier {
  JmDomainStore._();

  static final JmDomainStore instance = JmDomainStore._();

  final _store = JsonStore('jm_domain.json');
  String? _host;
  bool _loaded = false;

  String? get host => _host;

  Future<void> load() async {
    if (_loaded) return;
    try {
      final rows = await _store.readList();
      if (rows.isNotEmpty) {
        final host = rows.first['host']?.toString().trim() ?? '';
        if (host.isNotEmpty) _host = host;
      }
    } catch (_) {
      // 读取失败就用默认线路，不影响源启动。
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> setHost(String host) async {
    final h = host.trim();
    if (h.isEmpty) return;
    _host = h;
    notifyListeners();
    await _store.writeList([
      {'host': h},
    ]);
  }
}
