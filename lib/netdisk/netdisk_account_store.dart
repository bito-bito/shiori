import 'package:flutter/foundation.dart';

import '../store/json_store.dart';
import 'netdisk_models.dart';

class NetdiskAccount {
  const NetdiskAccount({this.cookie = '', this.nickname = ''});

  final String cookie;
  final String nickname;

  bool get loggedIn => cookie.trim().isNotEmpty;
}

/// 百度/夸克登录 Cookie 的本机保存。登录在 App 内网页完成，不向仓库/安装包写入任何凭据。
class NetdiskAccountStore extends ChangeNotifier {
  NetdiskAccountStore._();

  static final NetdiskAccountStore instance = NetdiskAccountStore._();

  final _store = JsonStore('netdisk_accounts.json');
  final Map<NetdiskProvider, NetdiskAccount> _accounts = {};
  bool _loaded = false;

  bool get loaded => _loaded;

  NetdiskAccount account(NetdiskProvider provider) =>
      _accounts[provider] ?? const NetdiskAccount();

  String cookie(NetdiskProvider provider) => account(provider).cookie;

  bool isLoggedIn(NetdiskProvider provider) => account(provider).loggedIn;

  Future<void> load() async {
    final rows = await _store.readList();
    _accounts.clear();
    for (final row in rows) {
      final provider = NetdiskProviderInfo.fromKey(
        row['provider'] as String?,
      );
      if (provider == null) continue;
      final cookie = sanitizeCookieHeader(row['cookie'] as String?);
      if (cookie.isEmpty) continue;
      _accounts[provider] = NetdiskAccount(
        cookie: cookie,
        nickname: '${row['nickname'] ?? ''}',
      );
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> saveCookie(
    NetdiskProvider provider,
    String cookie, {
    String nickname = '',
  }) async {
    final clean = sanitizeCookieHeader(cookie);
    _accounts[provider] = NetdiskAccount(
      cookie: clean,
      nickname: nickname.trim(),
    );
    notifyListeners();
    await _persist();
  }

  Future<void> updateCookie(NetdiskProvider provider, String cookie) async {
    final clean = sanitizeCookieHeader(cookie);
    if (clean.isEmpty) return;
    final old = account(provider);
    if (old.cookie == clean) return;
    _accounts[provider] = NetdiskAccount(
      cookie: clean,
      nickname: old.nickname,
    );
    notifyListeners();
    await _persist();
  }

  Future<void> clear(NetdiskProvider provider) async {
    if (_accounts.remove(provider) == null) return;
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    await _store.writeList([
      for (final entry in _accounts.entries)
        {
          'provider': entry.key.name,
          'cookie': entry.value.cookie,
          'nickname': entry.value.nickname,
        },
    ]);
  }
}
