import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shiori/core/models.dart';
import 'package:shiori/core/source.dart';
import 'package:shiori/kira/models/novel_reader_settings.dart';
import 'package:shiori/sources/registry.dart';
import 'package:shiori/store/chapter_cache_store.dart';
import 'package:shiori/store/stores.dart';
import 'package:shiori/ui/pages/reader_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePathProvider extends PathProviderPlatform {
  _FakePathProvider(this.path);

  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _FakeComicSource extends Source {
  _FakeComicSource(this.imagePath);

  final String imagePath;

  @override
  String get key => 'fake_comic_reader';

  @override
  String get name => '测试漫画';

  @override
  MediaType get type => MediaType.comic;

  @override
  Future<List<SearchItem>> search(String keyword, {int page = 1}) async =>
      const [];

  @override
  Future<WorkDetail> loadDetail(String id) async => throw UnimplementedError();

  @override
  Future<ChapterContent> loadChapter(String detailId, String chapterId) async {
    return ComicContent([for (var i = 0; i < 30; i++) imagePath]);
  }
}

class _FakeNovelSource extends Source {
  @override
  String get key => 'fake_novel_reader';

  @override
  String get name => '测试小说';

  @override
  MediaType get type => MediaType.novel;

  @override
  Future<List<SearchItem>> search(String keyword, {int page = 1}) async =>
      const [];

  @override
  Future<WorkDetail> loadDetail(String id) async => throw UnimplementedError();

  @override
  Future<ChapterContent> loadChapter(String detailId, String chapterId) async {
    return NovelContent([
      const Block.heading('第一章'),
      for (var i = 0; i < 80; i++) Block.paragraph('这是用于测试阅读器控制面板的正文内容。' * 4),
    ]);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late PathProviderPlatform original;

  setUpAll(() {
    temp = Directory.systemTemp.createTempSync('shiori_reader_controls_');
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
    await ReaderPrefsStore.instance.load();
    await ReaderPrefsStore.instance.setComicMode('continuous');
  });

  testWidgets('漫画连续滚动可以向前也可以反向拉回', (tester) async {
    final imagePath = File('web/icons/Icon-512.png').absolute.path;
    final source = _FakeComicSource(imagePath);
    Sources.all.add(source);
    addTearDown(() => Sources.all.remove(source));

    const chapter = ChapterInfo(id: 'c1', title: '第 1 话', index: 0);
    await tester.pumpWidget(
      MaterialApp(
        home: ReaderPage(
          sourceKey: source.key,
          detailId: 'work',
          chapter: chapter,
          bookTitle: '测试漫画',
          chapters: const [chapter],
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);

    final scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    expect(scrollable.position.pixels, 0);

    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final forward = scrollable.position.pixels;
    expect(forward, greaterThan(0));

    await tester.drag(find.byType(ListView), const Offset(0, 450));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(scrollable.position.pixels, lessThan(forward));
  });

  testWidgets('小说阅读页轻点中间可以显示和隐藏底部控制面板', (tester) async {
    SharedPreferences.setMockInitialValues({
      NovelReaderSettings.storageKey: jsonEncode(
        const NovelReaderSettings(mode: NovelReaderMode.paged).toJson(),
      ),
    });

    final source = _FakeNovelSource();
    Sources.all.add(source);
    addTearDown(() => Sources.all.remove(source));

    const chapter = ChapterInfo(id: 'c1', title: '第一章', index: 0);
    await tester.pumpWidget(
      MaterialApp(
        home: ReaderPage(
          sourceKey: source.key,
          detailId: 'work',
          chapter: chapter,
          bookTitle: '测试小说',
          chapters: const [chapter],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    expect(find.byTooltip('上一话').hitTestable(), findsNothing);

    await tester.tapAt(const Offset(400, 150));
    await tester.pumpAndSettle();

    expect(find.byTooltip('上一话').hitTestable(), findsOneWidget);
    expect(find.text('收藏').hitTestable(), findsOneWidget);
    expect(find.text('下载').hitTestable(), findsOneWidget);
    expect(find.text('分享').hitTestable(), findsOneWidget);
    expect(find.text('自动').hitTestable(), findsOneWidget);

    await tester.tap(find.text('自动').hitTestable());
    await tester.pump();
    expect(find.text('暂停').hitTestable(), findsOneWidget);
    expect(find.text('自动速度').hitTestable(), findsOneWidget);

    await tester.tap(find.text('暂停').hitTestable());
    await tester.pump();
    expect(find.text('自动').hitTestable(), findsOneWidget);

    await tester.tapAt(const Offset(400, 150));
    await tester.pumpAndSettle();
    expect(find.byTooltip('上一话').hitTestable(), findsNothing);
  });

  testWidgets('已有离线缓存的章节在源不可用时也能打开', (tester) async {
    SharedPreferences.setMockInitialValues({});

    final saved = await tester.runAsync(() async {
      return ChapterCacheStore.instance.saveChapter(
        sourceKey: 'offline_source',
        detailId: 'offline_work',
        chapterId: 'offline_chapter',
        workTitle: '离线小说',
        chapterTitle: '离线章节',
        kind: 'novel',
        chapterIndex: 0,
        content: NovelContent([
          const Block.heading('离线章节'),
          const Block.paragraph('离线正文内容，不需要连接源也能读到。'),
        ]),
      );
    });
    expect(saved, isNotNull);

    const chapter = ChapterInfo(id: 'offline_chapter', title: '离线章节', index: 0);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: ReaderPage(
            sourceKey: 'offline_source',
            detailId: 'offline_work',
            chapter: chapter,
            bookTitle: '离线小说',
            chapters: const [chapter],
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(find.text('离线正文内容，不需要连接源也能读到。'), findsOneWidget);
  });
}
