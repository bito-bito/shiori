import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/core/models.dart';
import 'package:shiori/core/source.dart';
import 'package:shiori/sources/registry.dart';
import 'package:shiori/ui/pages/source_search_page.dart';

class _FakeSiteSource extends Source {
  @override
  String get key => 'fake_site_search';

  @override
  String get name => '测试站点';

  @override
  MediaType get type => MediaType.comic;

  int pageCalls = 0;
  List<String>? lastOptions;

  @override
  Future<List<SearchItem>> search(String keyword, {int page = 1}) async =>
      (await searchPage(keyword, page: page)).items;

  @override
  Future<SearchPageResult> searchPage(
    String keyword, {
    int page = 1,
    List<String>? options,
  }) async {
    pageCalls++;
    lastOptions = options;
    return SearchPageResult(
      maxPage: 2,
      items: [
        SearchItem(
          sourceKey: key,
          id: '$keyword-$page-1',
          title: '$keyword 第$page页 1',
          tags: const ['其它'],
        ),
        SearchItem(
          sourceKey: key,
          id: '$keyword-$page-2',
          title: '$keyword 第$page页 2',
          tags: const ['恋爱', '搞笑'],
        ),
      ],
    );
  }

  @override
  Future<List<SourceSearchOption>> searchOptions() async => const [
        SourceSearchOption(
          label: '排序',
          defaultValue: 'a',
          values: [
            SourceSearchOptionValue('a', '最新'),
            SourceSearchOptionValue('b', '总排行'),
          ],
        ),
      ];

  @override
  Future<WorkDetail> loadDetail(String id) async => throw UnimplementedError();

  @override
  Future<ChapterContent> loadChapter(
    String detailId,
    String chapterId,
  ) async =>
      throw UnimplementedError();
}

void main() {
  testWidgets('站点搜索页支持选项、标签展示和加载下一页', (tester) async {
    final source = _FakeSiteSource();
    Sources.all.add(source);
    addTearDown(() => Sources.all.remove(source));

    await tester.pumpWidget(
      MaterialApp(
        home: SourceSearchPage(
          sourceKey: source.key,
          initialKeyword: '碧蓝档案',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('测试站点'), findsOneWidget);
    expect(find.text('碧蓝档案 第1页 1'), findsOneWidget);
    expect(find.text('其它'), findsWidgets);
    expect(find.text('第 1 / 2 页'), findsOneWidget);

    // 打开排序选项并切换。
    await tester.tap(find.byTooltip('搜索选项'));
    await tester.pumpAndSettle();
    expect(find.text('排序'), findsOneWidget);
    await tester.tap(find.text('总排行'));
    await tester.pump();
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(source.lastOptions, ['b']);
    expect(find.text('碧蓝档案 第1页 1'), findsOneWidget);

    // 加载第二页。
    await tester.tap(find.text('加载下一页（2/2）'));
    await tester.pumpAndSettle();
    expect(find.text('碧蓝档案 第2页 1'), findsOneWidget);
    expect(find.text('碧蓝档案 第2页 2'), findsOneWidget);
    expect(source.pageCalls, greaterThanOrEqualTo(3));
    expect(tester.takeException(), isNull);
  });
}
