import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/core/models.dart';
import 'package:shiori/core/source.dart';
import 'package:shiori/kira/models/novel_reader_settings.dart';
import 'package:shiori/sources/registry.dart';
import 'package:shiori/ui/pages/reader_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeNovelSource extends Source {
  @override
  String get key => 'fake_paged_novel';

  @override
  String get name => '测试源';

  @override
  MediaType get type => MediaType.novel;

  @override
  Future<List<SearchItem>> search(String keyword, {int page = 1}) async =>
      const [];

  @override
  Future<WorkDetail> loadDetail(String id) async => throw UnimplementedError();

  @override
  Future<ChapterContent> loadChapter(
    String detailId,
    String chapterId,
  ) async {
    return NovelContent([
      const Block.heading('起航'),
      for (var i = 0; i < 200; i++)
        Block.paragraph(
          '第 ${i + 1} 段。${'这是用于测试翻页布局的长文本内容。' * 3}',
        ),
    ]);
  }
}

void main() {
  testWidgets('阅读器翻页模式可以分页并翻页', (tester) async {
    SharedPreferences.setMockInitialValues({
      NovelReaderSettings.storageKey: jsonEncode(
        const NovelReaderSettings(mode: NovelReaderMode.paged).toJson(),
      ),
    });

    final source = _FakeNovelSource();
    Sources.all.add(source);
    addTearDown(() => Sources.all.remove(source));

    const chapter = ChapterInfo(
      id: 'c0',
      title: '第一章 这是一个特别长的章节标题用来测试翻页页眉在最多三行时的测量与排版',
      index: 1,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ReaderPage(
          sourceKey: source.key,
          detailId: 'book',
          chapter: chapter,
          bookTitle: '测试之书',
          chapters: const [chapter],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(PageView), findsOneWidget);

    String pageIndicator() {
      final texts = tester.widgetList<Text>(find.byType(Text));
      for (final text in texts) {
        final data = text.data;
        if (data != null && RegExp(r'^\d+ / \d+$').hasMatch(data)) {
          return data;
        }
      }
      return '';
    }

    final first = pageIndicator();
    expect(first, isNotEmpty);
    final total = int.parse(first.split(' / ').last);
    expect(total, greaterThan(2));

    // 点页面右侧翻到下一页。
    await tester.tapAt(const Offset(720, 300));
    await tester.pumpAndSettle();
    expect(find.text('2 / $total').hitTestable(), findsOneWidget);
    expect(pageIndicator(), '2 / $total');

    // 底部「下一页」箭头也能翻页（走 ReaderPage → 翻页视图的联动）。
    await tester.tap(find.byTooltip('下一页'));
    await tester.pumpAndSettle();
    expect(find.text('3 / $total').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
