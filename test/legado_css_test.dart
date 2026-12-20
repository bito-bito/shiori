import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/legado/rule/analyze_rule.dart';

const _html = '<div class="x">'
    '<p>p0</p><p>p1</p><p>p2</p><p>p3</p><p>p4</p>'
    '</div>';

List<String> _texts(AnalyzeRule rule, String selector) {
  final items = rule.getList(selector);
  return [
    for (final it in items) rule.getString('text', scope: it),
  ];
}

void main() {
  test('Legado 列表位置/排除语法', () {
    final rule = AnalyzeRule(content: _html, baseUrl: 'https://example.com');

    expect(_texts(rule, 'class.x@tag.p'),
        ['p0', 'p1', 'p2', 'p3', 'p4']);

    // !0:1:2 排除 0、1、2
    expect(_texts(rule, 'class.x@tag.p!0:1:2'), ['p3', 'p4']);

    // .0:1:3 选 0、1、3
    expect(_texts(rule, 'class.x@tag.p.0:1:3'), ['p0', 'p1', 'p3']);

    // 方括号区间排除 [!0:2]
    expect(_texts(rule, 'class.x@tag.p[!0:2]'), ['p3', 'p4']);

    // 方括号带步长 [0:4:2]
    expect(_texts(rule, 'class.x@tag.p[0:4:2]'), ['p0', 'p2', 'p4']);

    // [-1:0] 反向
    expect(_texts(rule, 'class.x@tag.p[-1:0]'),
        ['p4', 'p3', 'p2', 'p1', 'p0']);

    // 单个负索引 .-1
    expect(rule.getString('class.x@tag.p.-1@text'), 'p4');

    // 多个 class 写在一个 class token 里
    const html2 = '<div class="a b"><span>x</span></div>';
    final rule2 = AnalyzeRule(content: html2, baseUrl: 'https://example.com');
    expect(rule2.getList('class.a b@tag.span').length, 1);
  });
}
