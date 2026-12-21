import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shiori/core/models.dart';
import 'package:shiori/core/source.dart';
import 'package:shiori/sources/registry.dart';
import 'package:shiori/ui/pages/search_page.dart';
import 'package:shiori/ui/pages/source_search_page.dart';

class _FakePreviewSource extends Source {
  @override
  String get key => 'fake_preview';

  @override
  String get name => '测试站点';

  @override
  MediaType get type => MediaType.comic;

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

  @override
  Future<WorkDetail> loadDetail(String id) async => throw UnimplementedError();

  @override
  Future<ChapterContent> loadChapter(
    String detailId,
    String chapterId,
  ) async =>
      throw UnimplementedError();
}

class _FakePathProvider extends PathProviderPlatform {
  _FakePathProvider(this.path);

  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('聚合搜索按源显示一行预览并可打开站内搜索', (tester) async {
    final temp = Directory.systemTemp.createTempSync('shiori_search_preview_');
    final originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(temp.path);
    addTearDown(() {
      PathProviderPlatform.instance = originalPathProvider;
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });

    final fake = _FakePreviewSource();
    final originalSources = List<Source>.from(Sources.all);
    Sources.all
      ..clear()
      ..add(fake);
    addTearDown(() {
      Sources.all
        ..clear()
        ..addAll(originalSources);
    });

    await tester.pumpWidget(const MaterialApp(home: SearchPage()));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '碧蓝档案');
    await tester.runAsync(() async {
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('测试站点'), findsOneWidget);
    expect(find.text('2+'), findsOneWidget);
    expect(find.text('碧蓝档案 第1页 1'), findsOneWidget);
    expect(find.text('其它'), findsWidgets);
    expect(find.byTooltip('在该站点搜索'), findsOneWidget);

    await tester.tap(find.byTooltip('在该站点搜索'));
    await tester.pumpAndSettle();
    expect(find.byType(SourceSearchPage), findsOneWidget);
    expect(find.text('碧蓝档案 第1页 1'), findsOneWidget);
  });
}
