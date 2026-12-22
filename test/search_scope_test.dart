import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/core/models.dart';
import 'package:shiori/core/search_contains.dart';
import 'package:shiori/runtime/js_bridge.dart';

void main() {
  test('禁漫搜索范围写入 main_tag', () {
    const url = 'https://www.cdnsha.org/search?search_query=Kawa&o=mr';
    final scoped = applyJmSearchScope(url, SearchScope.author);
    final params = Uri.parse(scoped).queryParameters;
    expect(params['search_query'], 'Kawa');
    expect(params['o'], 'mr');
    expect(params['main_tag'], '2');
  });

  test('综合、全字段和非搜索请求不修改地址', () {
    const url = 'https://www.cdnsha.org/search?search_query=Kawa&o=mr';
    expect(applyJmSearchScope(url, SearchScope.all), url);
    expect(applyJmSearchScope(url, SearchScope.site), url);
    const detail = 'https://www.cdnsha.org/album?id=123';
    expect(applyJmSearchScope(detail, SearchScope.author), detail);
    final work = applyJmSearchScope(url, SearchScope.work);
    expect(Uri.parse(work).queryParameters['main_tag'], '1');
  });

  test('未知范围名回退为全字段，旧 title 迁移为综合', () {
    expect(SearchScope.fromName('nope'), SearchScope.all);
    expect(SearchScope.fromName('tag'), SearchScope.tag);
    expect(SearchScope.fromName('title'), SearchScope.site);
  });

  test('多字段结果合并会去重并取最大页数', () {
    SearchItem item(String id) => SearchItem(
          sourceKey: 'jm',
          id: id,
          title: '作品 $id',
        );
    final merged = mergeSearchResults([
      SearchPageResult(items: [item('1'), item('2')], maxPage: 2),
      SearchPageResult(items: [item('2'), item('3')]),
      SearchPageResult(items: [item('3'), item('4')], maxPage: 5),
    ]);
    expect(merged.items.map((e) => e.id).toList(), ['1', '2', '3', '4']);
    expect(merged.maxPage, 5);
  });

  test('作者包含补查只对 4 个以上 ASCII 单词生成 3 字符前缀', () {
    expect(authorContainsPrefix('Kawa'), 'Kaw');
    expect(authorContainsPrefix('KawaGawa'), 'Kaw');
    expect(authorContainsPrefix('Kaw'), isNull);
    expect(authorContainsPrefix('Kawa Gawa'), isNull);
    expect(authorContainsPrefix('姐姐大赛'), isNull);
  });

  test('作者补查只在精确作者命中时触发，并按作者名包含过滤', () {
    SearchItem item(String id, String author) => SearchItem(
          sourceKey: 'jm',
          id: id,
          title: '作品 $id',
          author: author,
        );
    final exact = [item('1', 'Kawa')];
    final compound = [item('2', 'KawaGawa')];
    expect(directAuthorHasExactMatch('kawa', exact), true);
    expect(directAuthorHasExactMatch('Kawa', compound), false);

    final filtered = filterAuthorContains(
      [item('1', 'Kawa'), item('2', 'KawaGawa'), item('3', 'InuCreamice')],
      'Kawa',
    );
    expect(filtered.map((e) => e.id).toList(), ['1', '2']);
  });
}
