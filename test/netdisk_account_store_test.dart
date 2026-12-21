import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shiori/netdisk/netdisk_account_store.dart';
import 'package:shiori/netdisk/netdisk_models.dart';

class _FakePathProvider extends PathProviderPlatform {
  _FakePathProvider(this.path);

  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('网盘登录 Cookie 会清洗并跨加载保留', () async {
    final temp = Directory.systemTemp.createTempSync('shiori_netdisk_account_');
    final original = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(temp.path);
    addTearDown(() async {
      PathProviderPlatform.instance = original;
      final store = NetdiskAccountStore.instance;
      await store.clear(NetdiskProvider.baidu);
      await store.clear(NetdiskProvider.quark);
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });

    final store = NetdiskAccountStore.instance;
    await store.load();
    await store.clear(NetdiskProvider.baidu);
    await store.clear(NetdiskProvider.quark);
    await store.saveCookie(
      NetdiskProvider.baidu,
      'Cookie: bad; BDUSS=abc; STOKEN=def; empty=; undefined=undefined',
      nickname: '测试账号',
    );
    expect(
      store.cookie(NetdiskProvider.baidu),
      'BDUSS=abc; STOKEN=def',
    );

    await store.load();
    expect(store.isLoggedIn(NetdiskProvider.baidu), isTrue);
    expect(store.account(NetdiskProvider.baidu).nickname, '测试账号');
    expect(
      store.cookie(NetdiskProvider.baidu),
      'BDUSS=abc; STOKEN=def',
    );
  });
}
