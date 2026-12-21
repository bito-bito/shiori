import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/core/models.dart';
import 'package:shiori/core/source.dart';
import 'package:shiori/sources/registry.dart';
import 'package:shiori/ui/pages/detail_page.dart';
import 'package:shiori/ui/pages/source_search_page.dart';

class _FakeDetailSource extends Source {
  @override
  String get key => 'fake_detail_tags';

  @override
  String get name => '测试站点';

  @override
  MediaType get type => MediaType.comic;

  @override
  Future<WorkDetail> loadDetail(String id) async => WorkDetail(
        sourceKey: key,
        id: id,
        title: '碧蓝档案',
        author: 'Sachi_p',
        description: '测试用作品',
        chapters: const [
          ChapterInfo(id: 'c1', title: '第1话', index: 1),
        ],
        tags: const ['中出', '透视', '作品', '角色'],
        tagGroups: const [
          TagGroup(key: 'Author', values: ['Sachi_p']),
          TagGroup(key: 'Tag', values: ['中出', '透视']),
          TagGroup(key: 'Work', values: ['蔚蓝档案']),
          TagGroup(key: 'Actor', values: ['老师', '早濑优香']),
          TagGroup(key: 'View', values: ['4388']),
          TagGroup(key: 'Update', values: ['2026-12-20']),
        ],
      );

  @override
  Future<ChapterContent> loadChapter(
    String detailId,
    String chapterId,
  ) async =>
      throw UnimplementedError();

  @override
  Future<List<SearchItem>> search(String keyword, {int page = 1}) async =>
      (await searchPage(keyword, page: page)).items;

  @override
  Future<SearchPageResult> searchPage(
    String keyword, {
    int page = 1,
    List<String>? options,
  }) async =>
      SearchPageResult(
        maxPage: 1,
        items: [
          SearchItem(
            sourceKey: key,
            id: 'tag-$keyword',
            title: '按标签搜索：$keyword',
            tags: const ['其它'],
          ),
        ],
      );
}

void main() {
  testWidgets('详情页分组显示站点标签，点击标签可进入站内搜索', (tester) async {
    tester.view.physicalSize = const Size(600, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fake = _FakeDetailSource();
    final originalSources = List<Source>.from(Sources.all);
    Sources.all
      ..clear()
      ..add(fake);
    addTearDown(() {
      Sources.all
        ..clear()
        ..addAll(originalSources);
    });

    await tester.pumpWidget(
      MaterialApp(
        home: DetailPage(sourceKey: fake.key, workId: '1'),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('信息'), findsOneWidget);
    expect(find.text('作者'), findsOneWidget);
    expect(find.text('标签'), findsOneWidget);
    expect(find.text('作品'), findsOneWidget);
    expect(find.text('角色'), findsOneWidget);
    expect(find.text('浏览量'), findsOneWidget);
    expect(find.text('更新时间'), findsOneWidget);
    expect(find.text('中出'), findsOneWidget);

    await tester.tap(find.text('中出'));
    await tester.pumpAndSettle();
    expect(find.byType(SourceSearchPage), findsOneWidget);
    expect(find.text('按标签搜索：中出'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
