import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/core/models.dart';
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
}
