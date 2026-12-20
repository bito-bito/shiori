import 'package:flutter/foundation.dart';

import '../store/json_store.dart';

/// Legado 书源的 Cookie 管理。
///
/// - `manual`：用户粘贴的 Cookie 字符串（`a=b; c=d`），优先级最高，可用于
///   已登录站点的 Cookie 导入
/// - `auto`：各域名从 `Set-Cookie` 自动收集的 Cookie
class LegadoCookieStore extends ChangeNotifier {
  LegadoCookieStore._();

  static final LegadoCookieStore instance = LegadoCookieStore._();

  final _store = JsonStore('legado_cookies.json');
  bool _loaded = false;

  /// key = 书源的 bookSourceUrl
  final Map<String, String> _manual = {};
  final Map<String, Map<String, Map<String, String>>> _auto = {};

  bool get loaded => _loaded;

  Future<void> load() async {
    final rows = await _store.readList();
    _manual.clear();
    _auto.clear();
    for (final r in rows) {
      final key = r['key'] as String? ?? '';
      if (key.isEmpty) continue;
      final manual = r['manual'] as String? ?? '';
      if (manual.isNotEmpty) _manual[key] = manual;
      final auto = r['auto'];
      if (auto is Map) {
        final perHost = <String, Map<String, String>>{};
        auto.forEach((host, cookies) {
          if (cookies is Map) {
            perHost['$host'] = {
              for (final e in cookies.entries) '${e.key}': '${e.value}',
            };
          }
        });
        if (perHost.isNotEmpty) _auto[key] = perHost;
      }
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _persist() async {
    final keys = {..._manual.keys, ..._auto.keys};
    await _store.writeList([
      for (final k in keys)
        {
          'key': k,
          'manual': _manual[k] ?? '',
          'auto': _auto[k] ?? const <String, dynamic>{},
        }
    ]);
  }

  String manualCookie(String key) => _manual[key] ?? '';

  bool hasManualCookie(String key) => (_manual[key] ?? '').trim().isNotEmpty;

  Future<void> setManualCookie(String key, String value) async {
    final v = value.trim();
    if (v.isEmpty) {
      _manual.remove(key);
    } else {
      _manual[key] = v;
    }
    notifyListeners();
    await _persist();
  }

  Future<void> clearManualCookie(String key) async {
    _manual.remove(key);
    notifyListeners();
    await _persist();
  }

  Future<void> clearAutoCookies(String key) async {
    _auto.remove(key);
    notifyListeners();
    await _persist();
  }

  /// 生成要附加到请求上的 Cookie 头（自动收集的 + 手动粘贴的，手动优先）。
  String headerFor(String key, Uri uri) {
    if (key.isEmpty) return '';
    final parts = <String>[];
    final auto = _auto[key];
    if (auto != null) {
      final host = uri.host;
      final names = <String, String>{};
      auto.forEach((h, cookies) {
        if (host == h || host.endsWith('.$h')) {
          names.addAll(cookies);
        }
      });
      for (final e in names.entries) {
        parts.add('${e.key}=${e.value}');
      }
    }
    final manual = _manual[key];
    if (manual != null && manual.trim().isNotEmpty) {
      final manualNames = <String>{};
      for (final p in manual.split(';')) {
        final kv = p.trim();
        final i = kv.indexOf('=');
        if (i > 0) manualNames.add(kv.substring(0, i).trim());
      }
      final filtered = parts.where((p) {
        final i = p.indexOf('=');
        if (i <= 0) return true;
        return !manualNames.contains(p.substring(0, i));
      }).toList();
      return [...filtered, manual.trim()].join('; ');
    }
    return parts.join('; ');
  }

  /// 收集响应里的 Set-Cookie。
  ///
  /// package:http 会把多行 `set-cookie` 用逗号合并，所以按“逗号后跟 name=”拆分，
  /// 避免误伤 Expires 里的 `Wed, 21 Oct ...`。
  Future<void> saveFromResponse(
    String key,
    Uri uri,
    String? setCookieHeader,
  ) async {
    if (key.isEmpty ||
        setCookieHeader == null ||
        setCookieHeader.trim().isEmpty) {
      return;
    }
    final host = uri.host;
    final map = _auto.putIfAbsent(key, () => {});
    final cookies = map.putIfAbsent(host, () => {});
    var changed = false;
    final parts = setCookieHeader.split(RegExp(r',(?=\s*[A-Za-z0-9_\-]+=)'));
    for (final part in parts) {
      final first = part.split(';').first.trim();
      final i = first.indexOf('=');
      if (i <= 0) continue;
      final name = first.substring(0, i).trim();
      final value = first.substring(i + 1).trim();
      if (name.isEmpty) continue;
      if (value.isEmpty ||
          RegExp(r'^"?deleted"?$', caseSensitive: false).hasMatch(value)) {
        if (cookies.remove(name) != null) changed = true;
        continue;
      }
      if (cookies[name] != value) {
        cookies[name] = value;
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
      try {
        await _persist();
      } catch (_) {
        // 测试环境（没有 path_provider）下静默忽略
      }
    }
  }
}
