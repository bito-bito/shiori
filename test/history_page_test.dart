import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shiori/core/models.dart';
import 'package:shiori/store/stores.dart';
import 'package:shiori/ui/pages/history_page.dart';

class _FakePathProvider extends PathProviderPlatform {
  _FakePathProvider(this.path);

  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('历史页可以长按多选并批量删除', (tester) async {
    final temp = Directory.systemTemp.createTempSync('shiori_history_');
    final original = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(temp.path);
    addTearDown(() {
      PathProviderPlatform.instance = original;
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });

    await tester.runAsync(() async {
      await HistoryStore.instance.clear();
      final now = DateTime.now();
      for (final i in [1, 2, 3]) {
        await HistoryStore.instance.record(
          HistoryItem(
            sourceKey: 'fake_source',
            id: 'work-$i',
            title: '测试书 $i',
            chapterTitle: '第 $i 话',
            readAt: now.subtract(Duration(minutes: i)),
          ),
        );
      }
    });

    await tester.pumpWidget(const MaterialApp(home: HistoryPage()));
    await tester.pumpAndSettle();
    expect(find.text('测试书 1'), findsOneWidget);
    expect(find.text('测试书 2'), findsOneWidget);
    expect(find.text('测试书 3'), findsOneWidget);

    await tester.tap(find.byTooltip('多选'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('测试书 1'));
    await tester.longPress(find.text('测试书 2'));
    await tester.pumpAndSettle();

    expect(find.text('已选 2'), findsOneWidget);
    await tester.tap(find.byTooltip('删除所选'));
    await tester.pumpAndSettle();
    expect(find.textContaining('会删除选中的 2 条阅读记录'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pump();
    await tester.runAsync(() async {
      for (var i = 0; i < 100; i++) {
        if (HistoryStore.instance.items.length == 1) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await tester.pumpAndSettle();

    expect(find.text('测试书 1'), findsNothing);
    expect(find.text('测试书 2'), findsNothing);
    expect(find.text('测试书 3'), findsOneWidget);
    expect(HistoryStore.instance.items.length, 1);
  });
}
