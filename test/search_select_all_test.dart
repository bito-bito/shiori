import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shiori/core/models.dart';
import 'package:shiori/core/source.dart';
import 'package:shiori/sources/registry.dart';
import 'package:shiori/store/stores.dart';
import 'package:shiori/ui/pages/search_page.dart';

class _FakeSource extends Source {
  _FakeSource(this.key, this.name);

  @override
  final String key;

  @override
  final String name;

  @override
  MediaType get type => MediaType.comic;

  @override
  Future<List<SearchItem>> search(String keyword, {int page = 1}) async =>
      const [];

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

  testWidgets('聚合搜索来源支持一键全选和取消全选', (tester) async {
    tester.view.physicalSize = const Size(600, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final temp = Directory.systemTemp.createTempSync('shiori_select_all_');
    final originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(temp.path);
    addTearDown(() {
      PathProviderPlatform.instance = originalPathProvider;
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });

    final sourceA = _FakeSource('fake_select_a', '测试源甲');
    final sourceB = _FakeSource('fake_select_b', '测试源乙');
    final originalSources = List<Source>.from(Sources.all);
    Sources.all
      ..clear()
      ..addAll([sourceA, sourceB]);
    addTearDown(() {
      Sources.all
        ..clear()
        ..addAll(originalSources);
    });

    await tester.runAsync(() async {
      await SearchPrefsStore.instance.load();
      await SearchPrefsStore.instance.setScope('aggregate');
      await SearchPrefsStore.instance.setMediaType('all');
      await SearchPrefsStore.instance
          .setSelectedSources({sourceA.key, sourceB.key});
    });

    await tester.pumpWidget(const MaterialApp(home: SearchPage()));
    await tester.pumpAndSettle();

    FilterChip chipFor(String name) =>
        tester.widget<FilterChip>(find.widgetWithText(FilterChip, name));

    expect(chipFor('测试源甲').selected, isTrue);
    expect(chipFor('测试源乙').selected, isTrue);
    expect(find.text('已选 2 / 2'), findsOneWidget);
    expect(find.text('取消全选'), findsOneWidget);

    // 取消一个源后，全选按钮可用。
    await tester.tap(find.widgetWithText(FilterChip, '测试源甲'));
    await tester.pump();
    expect(chipFor('测试源甲').selected, isFalse);
    expect(find.text('已选 1 / 2'), findsOneWidget);
    expect(find.text('全选'), findsOneWidget);

    await tester.tap(find.text('全选'));
    await tester.pump();
    expect(chipFor('测试源甲').selected, isTrue);
    expect(chipFor('测试源乙').selected, isTrue);
    expect(find.text('已选 2 / 2'), findsOneWidget);
    expect(find.text('取消全选'), findsOneWidget);

    await tester.tap(find.text('取消全选'));
    await tester.pump();
    expect(chipFor('测试源甲').selected, isFalse);
    expect(chipFor('测试源乙').selected, isFalse);
    expect(find.text('已选 0 / 2'), findsOneWidget);
    expect(find.text('全选'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
