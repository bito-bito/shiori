import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shiori/core/models.dart';
import 'package:shiori/store/chapter_cache_store.dart';

class _FakePathProvider extends PathProviderPlatform {
  _FakePathProvider(this.path);

  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final png = Uint8List.fromList([
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    0x00,
    0x00,
  ]);

  late Directory temp;
  late PathProviderPlatform original;

  setUpAll(() {
    temp = Directory.systemTemp.createTempSync('shiori_chapter_cache_');
    original = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(temp.path);
  });

  tearDownAll(() {
    PathProviderPlatform.instance = original;
    try {
      temp.deleteSync(recursive: true);
    } catch (_) {}
  });

  setUp(() async {
    final index = File('${temp.path}/chapter_cache.json');
    if (await index.exists()) await index.delete();
    final dir = Directory('${temp.path}/chapter_cache');
    if (await dir.exists()) await dir.delete(recursive: true);
    await ChapterCacheStore.instance.load();
  });

  Future<Uint8List> fakeFetcher(String url, ComicImageConfig? config) async =>
      png;

  test('漫画整话缓存后可用本地文件还原', () async {
    final content = ComicContent(
      ['https://example.com/1.jpg', 'https://example.com/2.jpg'],
      imageConfigs: const [
        ComicImageConfig(headers: {'Referer': 'https://example.com'}),
        ComicImageConfig(headers: {'Referer': 'https://example.com'}),
      ],
    );
    final entry = await ChapterCacheStore.instance.saveChapter(
      sourceKey: 'jm',
      detailId: 'work',
      chapterId: 'c1',
      workTitle: '测试漫画',
      chapterTitle: '第 1 话',
      kind: 'comic',
      chapterIndex: 0,
      content: content,
      chapterGroup: '第 1 话',
      imageFetcher: fakeFetcher,
    );

    expect(entry, isNotNull);
    expect(entry!.isComic, isTrue);
    expect(entry.pageFiles.length, 2);
    expect(ChapterCacheStore.instance.contains('jm', 'work', 'c1'), isTrue);

    final loaded =
        await ChapterCacheStore.instance.loadContent(entry) as ComicContent;
    expect(loaded.pages.length, 2);
    expect(File(loaded.pages.first).existsSync(), isTrue);
    expect(await File(loaded.pages.first).readAsBytes(), png);
  });

  test('小说正文与插图会保存到本地，插图路径会在加载时改写', () async {
    final content = NovelContent([
      const Block.heading('标题'),
      const Block.paragraph('正文内容'),
      const Block.image('https://example.com/pic.jpg'),
    ]);
    final entry = await ChapterCacheStore.instance.saveChapter(
      sourceKey: 'legado',
      detailId: 'book',
      chapterId: 'c2',
      workTitle: '测试小说',
      chapterTitle: '第一章',
      kind: 'novel',
      chapterIndex: 0,
      content: content,
      imageFetcher: fakeFetcher,
    );

    expect(entry, isNotNull);
    expect(entry!.isComic, isFalse);
    expect(entry.imageFiles['https://example.com/pic.jpg'], isNotNull);

    final loaded =
        await ChapterCacheStore.instance.loadContent(entry) as NovelContent;
    expect(loaded.blocks.length, 3);
    expect(loaded.blocks.first.type, 'h');
    expect(loaded.blocks.last.type, 'img');
    expect(loaded.blocks.last.url, isNot('https://example.com/pic.jpg'));
    expect(File(loaded.blocks.last.url!).existsSync(), isTrue);
  });

  test('取消下载会清理临时文件且不写入索引', () async {
    var fetched = 0;
    final entry = await ChapterCacheStore.instance.saveChapter(
      sourceKey: 'jm',
      detailId: 'work2',
      chapterId: 'c3',
      workTitle: '取消测试',
      chapterTitle: '第 1 话',
      kind: 'comic',
      chapterIndex: 0,
      content: ComicContent(['https://example.com/page.jpg']),
      imageFetcher: (url, config) async {
        fetched++;
        return png;
      },
      isCancelled: () => fetched > 0,
    );

    expect(entry, isNull);
    expect(ChapterCacheStore.instance.contains('jm', 'work2', 'c3'), isFalse);
    final cacheDir = Directory('${temp.path}/chapter_cache');
    final leftovers = cacheDir.existsSync()
        ? cacheDir
              .listSync()
              .where((e) => e.uri.pathSegments.last.contains('.part'))
              .toList()
        : const <FileSystemEntity>[];
    expect(leftovers, isEmpty);
  });
}
