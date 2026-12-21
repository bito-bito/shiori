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

  test('综合范围和非搜索请求不修改地址', () {
    const url = 'https://www.cdnsha.org/search?search_query=Kawa&o=mr';
    expect(applyJmSearchScope(url, SearchScope.all), url);
    const detail = 'https://www.cdnsha.org/album?id=123';
    expect(applyJmSearchScope(detail, SearchScope.author), detail);
    final title = applyJmSearchScope(url, SearchScope.title);
    expect(Uri.parse(title).queryParameters['main_tag'], '1');
  });

  test('未知范围名回退为综合', () {
    expect(SearchScope.fromName('nope'), SearchScope.all);
    expect(SearchScope.fromName('tag'), SearchScope.tag);
  });
}
