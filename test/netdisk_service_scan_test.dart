import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/netdisk/baidu_client.dart';
import 'package:shiori/netdisk/netdisk_models.dart';
import 'package:shiori/netdisk/netdisk_service.dart';
import 'package:shiori/netdisk/quark_client.dart';

class _FakeQuarkClient extends QuarkClient {
  @override
  Future<NetdiskShare> fetchShare(NetdiskLink link, {String? cookie}) async {
    return NetdiskShare(
      provider: NetdiskProvider.quark,
      title: '测试分享',
      shortId: link.shareId,
      stoken: 'stoken',
    );
  }

  @override
  Future<List<NetdiskFile>> listFolder(
    NetdiskShare share, {
    required String pdirFid,
    String folder = '',
    String? cookie,
  }) async {
    NetdiskFile file(
      String id,
      String name, {
      int size = 1024,
      bool dir = false,
    }) =>
        NetdiskFile(
          provider: NetdiskProvider.quark,
          id: id,
          name: name,
          size: size,
          isDir: dir,
          folder: folder,
          shareId: share.shortId,
          stoken: share.stoken,
          token: dir ? null : 'token-$id',
        );
    if (pdirFid == '0') {
      return [
        file('folder', 'epub', dir: true),
        file('image', 'cover.jpg'),
        file('tiny', '共享说明.txt', size: 65),
      ];
    }
    if (pdirFid == 'folder') {
      return [
        file('book', '第一卷.epub', size: 2048),
        file('txt', '第二卷.txt', size: 1024),
        file('zip', '第三卷.txt.zip', size: 4096),
        file('other', 'notes.zip'),
      ];
    }
    return const [];
  }
}

void main() {
  test('网盘扫描递归文件夹并筛选 TXT/EPUB/txt.zip', () async {
    final link = const NetdiskLink(
      provider: NetdiskProvider.quark,
      shareId: 'share123',
    );
    final result = await NetdiskService(
      quark: _FakeQuarkClient(),
      baidu: BaiduClient(),
    ).scan(link, cookieOverride: '');
    expect(result.title, '测试分享');
    expect(result.files.map((f) => f.name).toList(), [
      '第一卷.epub',
      '第二卷.txt',
      '第三卷.txt.zip',
    ]);
    expect(result.ignored, 3);
    expect(result.foldersVisited, 2);
    expect(result.files.every((f) => f.folder == 'epub'), isTrue);
  });
}
