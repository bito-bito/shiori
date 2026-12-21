import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shiori/local/local_store.dart';

class _FakePathProvider extends PathProviderPlatform {
  _FakePathProvider(this.supportPath);

  final String supportPath;

  @override
  Future<String?> getApplicationSupportPath() async => supportPath;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late PathProviderPlatform original;
  late Directory localRoot;

  setUpAll(() async {
    temp = Directory.systemTemp.createTempSync('shiori_local_store_test_');
    original = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(temp.path);
    localRoot = Directory('${temp.path}/local_books');
    await localRoot.create(recursive: true);
  });

  tearDownAll(() {
    PathProviderPlatform.instance = original;
    try {
      temp.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> writeMeta(List<Map<String, dynamic>> rows) async {
    await File('${temp.path}/local_books.json')
        .writeAsString(jsonEncode(rows), flush: true);
  }

  String normPath(String path) => path.replaceAll('\\', '/');

  test('加载时把旧容器的绝对路径映射到当前容器', () async {
    const id = 'lb_stale_path';
    final bookDir = Directory('${localRoot.path}/$id');
    await Directory('${bookDir.path}/chapters').create(recursive: true);
    await File('${bookDir.path}/chapters/c0.json').writeAsString(jsonEncode({
      'id': 'c0',
      'title': '第一章',
      'blocks': [
        {'type': 'p', 'text': '旧路径也能读', 'url': null},
        {
          'type': 'img',
          'text': null,
          'url':
              '/var/mobile/Containers/Data/Application/OLD/Library/Application Support/local_books/$id/img_001.png',
        },
      ],
    }));
    await File('${bookDir.path}/cover.jpg').writeAsBytes([1, 2, 3]);
    await File('${bookDir.path}/img_001.png').writeAsBytes([137, 80, 78, 71]);

    await writeMeta([
      {
        'id': id,
        'title': '旧路径测试',
        'author': '作者',
        'cover':
            '/var/mobile/Containers/Data/Application/OLD/Library/Application Support/local_books/$id/cover.jpg',
        'fileType': 'txt',
        'fileName': '旧路径测试.txt',
        'filePath':
            '/var/mobile/Containers/Data/Application/OLD/Library/Application Support/local_books/$id/original.txt',
        'assetDir':
            '/var/mobile/Containers/Data/Application/OLD/Library/Application Support/local_books/$id',
        'description': null,
        'addedAt': '2026-01-01T00:00:00.000',
        'chapters': [
          {'id': 'c0', 'title': '第一章'}
        ],
      }
    ]);

    await LocalBookStore.instance.load();
    final meta = LocalBookStore.instance.byId(id)!;
    expect(normPath(meta.assetDir), normPath(bookDir.path));
    expect(normPath(meta.cover!), normPath('${bookDir.path}/cover.jpg'));

    final blocks = await LocalBookStore.instance.loadChapterBlocks(id, 'c0');
    expect(blocks[0].text, '旧路径也能读');
    expect(normPath(blocks[1].url!), normPath('${bookDir.path}/img_001.png'));
  });

  test('重复导入时修复损坏的旧记录', () async {
    final bytes = Uint8List.fromList(utf8.encode(
      '作者：风铃\n第一章 起航\n正文一\n第二章 继续\n正文二',
    ));
    final hash = sha256.convert(bytes).toString();
    final id = 'lb_${hash.substring(0, 16)}';
    final oldRoot =
        '/var/mobile/Containers/Data/Application/OLD/Library/Application Support/local_books/$id';

    await writeMeta([
      {
        'id': id,
        'title': '旧书',
        'author': '风铃',
        'cover': null,
        'fileType': 'txt',
        'fileName': '旧书.txt',
        'filePath': '$oldRoot/original.txt',
        'assetDir': oldRoot,
        'description': null,
        'addedAt': '2026-01-01T00:00:00.000',
        'chapters': [
          {'id': 'c0', 'title': '第一章 起航'}
        ],
      }
    ]);
    await LocalBookStore.instance.load();

    final meta = await LocalBookStore.instance.importBook(
      fileName: '旧书.txt',
      bytes: bytes,
    );
    expect(meta.id, id);
    expect(meta.chapters.length, 2);
    expect(File('${meta.assetDir}/chapters/c0.json').existsSync(), isTrue);
    expect(File('${meta.assetDir}/chapters/c1.json').existsSync(), isTrue);

    final blocks = await LocalBookStore.instance.loadChapterBlocks(id, 'c0');
    expect(blocks.single.text, '正文一');
  });

  test('章节文件丢失时从原始文件自动修复', () async {
    final bytes = Uint8List.fromList(utf8.encode(
      '作者：风铃\n第一章 起航\n正文一',
    ));
    final hash = sha256.convert(bytes).toString();
    final id = 'lb_${hash.substring(0, 16)}';
    final bookDir = Directory('${localRoot.path}/$id');
    await bookDir.create(recursive: true);
    await File('${bookDir.path}/original.txt').writeAsBytes(bytes);

    await writeMeta([
      {
        'id': id,
        'title': '自动修复',
        'author': '风铃',
        'cover': null,
        'fileType': 'txt',
        'fileName': '自动修复.txt',
        'filePath': '${bookDir.path}/original.txt',
        'assetDir': bookDir.path,
        'description': null,
        'addedAt': '2026-01-01T00:00:00.000',
        'chapters': [
          {'id': 'c0', 'title': '第一章 起航'}
        ],
      }
    ]);
    await LocalBookStore.instance.load();

    final blocks = await LocalBookStore.instance.loadChapterBlocks(id, 'c0');
    expect(blocks.single.text, '正文一');
    expect(LocalBookStore.instance.byId(id)!.title, '自动修复');
  });
}
