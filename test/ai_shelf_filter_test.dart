import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/ai/ai_models.dart';
import 'package:shiori/ai/shelf_filter.dart';
import 'package:shiori/core/models.dart';

void main() {
  ShelfItem item({
    String sourceKey = 'jm',
    String title = '春物',
    String? author,
    bool favorite = false,
    String? lastChapter,
  }) =>
      ShelfItem(
        sourceKey: sourceKey,
        id: title,
        title: title,
        author: author,
        favorite: favorite,
        lastChapter: lastChapter,
      );

  test('AI 书架筛选按类型、收藏、阅读、本地和关键词组合过滤', () {
    final localNovel = item(sourceKey: 'local', title: '本地春物');
    final favoriteComic = item(
      sourceKey: 'jm',
      title: '漫画春物',
      author: '作者甲',
      favorite: true,
    );
    const plan = AiShelfPlan(
      mediaType: 'comic',
      favorite: true,
      read: false,
      local: false,
      keyword: '春物',
    );
    bool match(ShelfItem i, {bool read = false}) => shelfItemMatchesAiPlan(
          i,
          plan,
          hasRead: read,
          sourceType: i.sourceKey == 'local' ? MediaType.novel : MediaType.comic,
        );
    expect(match(favoriteComic), isTrue);
    expect(match(localNovel), isFalse);
    expect(match(item(sourceKey: 'jm', title: '别的书', favorite: true)), isFalse);
  });

  test('AI 书架计划不指定条件时全部匹配', () {
    final novel = item(sourceKey: 'local', title: '任意');
    expect(
      shelfItemMatchesAiPlan(
        novel,
        const AiShelfPlan(),
        hasRead: false,
        sourceType: MediaType.novel,
      ),
      isTrue,
    );
  });

  test('AI 书架筛选区分已读和未读', () {
    final book = item(lastChapter: null);
    expect(
      shelfItemMatchesAiPlan(
        book,
        const AiShelfPlan(read: false),
        hasRead: false,
        sourceType: MediaType.comic,
      ),
      isTrue,
    );
    expect(
      shelfItemMatchesAiPlan(
        book,
        const AiShelfPlan(read: false),
        hasRead: true,
        sourceType: MediaType.comic,
      ),
      isFalse,
    );
  });
}
