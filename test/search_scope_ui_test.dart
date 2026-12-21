import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/core/models.dart';
import 'package:shiori/core/source.dart';
import 'package:shiori/sources/registry.dart';
import 'package:shiori/ui/pages/source_search_page.dart';

class _ScopeFakeSource extends Source {
  @override
  String get key => 'fake_scope';

  @override
  String get name => '范围测试';

  @override
  MediaType get type => MediaType.comic;

  SearchScope? lastScope;

  @override
  bool get supportsSearchScope => true;

  @override
  Future<List<SearchItem>> search(String keyword, {int page = 1}) async =>
      (await searchPageScoped(keyword, page: page)).items;

  @override
  Future<SearchPageResult> searchPage(
    String keyword, {
    int page = 1,
    List<String>? options,
  }) async =>
      searchPageScoped(keyword, page: page, options: options);

  @override
  Future<SearchPageResult> searchPageScoped(
    String keyword, {
    int page = 1,
    List<String>? options,
    SearchScope scope = SearchScope.all,
  }) async {
    lastScope = scope;
    return SearchPageResult(
      items: [
        SearchItem(
          sourceKey: key,
          id: '${scope.name}-$keyword',
          title: '$keyword·${scope.label}',
        ),
      ],
    );
  }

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
  testWidgets('作者标签进入时使用作者范围，切换筛选会重新搜索', (tester) async {
    final source = _ScopeFakeSource();
    final original = List<Source>.from(Sources.all);
    Sources.all
      ..clear()
      ..add(source);
    addTearDown(() {
      Sources.all
        ..clear()
        ..addAll(original);
    });

    await tester.pumpWidget(
      MaterialApp(
        home: SourceSearchPage(
          sourceKey: source.key,
          initialKeyword: 'Kawa',
          initialScope: SearchScope.author,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(source.lastScope, SearchScope.author);
    expect(find.text('Kawa·作者'), findsOneWidget);
    expect(find.text('搜索范围'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, '标签'));
    await tester.pumpAndSettle();

    expect(source.lastScope, SearchScope.tag);
    expect(find.text('Kawa·标签'), findsOneWidget);
  });
}
