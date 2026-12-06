import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/runtime/js_bridge.dart';

void main() {
  test('HtmlDocument + querySelector 桥接', () {
    final b = JsBridge();
    final doc = b.call({
      'op': 'doc',
      'html': '''
        <div class="list">
          <div class="item"><a href="/m/1">标题一</a><img data-src="c1.jpg"></div>
          <div class="item"><a href="/m/2">标题二</a><img data-src="c2.jpg"></div>
        </div>''',
    });
    expect(doc is int, true);

    final items = b.call({'op': 'qsa', 'h': doc, 'sel': '.item'}) as List;
    expect(items.length, 2);

    final first = items.first;
    final a = b.call({'op': 'qs', 'h': first, 'sel': 'a'});
    expect(b.call({'op': 'text', 'h': a}), '标题一');
    expect((b.call({'op': 'attrs', 'h': a}) as Map)['href'], '/m/1');

    final img = b.call({'op': 'qs', 'h': first, 'sel': 'img'});
    expect((b.call({'op': 'attrs', 'h': img}) as Map)['data-src'], 'c1.jpg');
  });

  test('找不到元素返回 -1', () {
    final b = JsBridge();
    final doc = b.call({'op': 'doc', 'html': '<div></div>'});
    expect(b.call({'op': 'qs', 'h': doc, 'sel': '.nope'}), -1);
  });

  test('编解码与哈希', () {
    final b = JsBridge();
    final b64 = b.call({'op': 'b64.encode', 's': '你好'});
    expect(utf8.decode(b.call({'op': 'b64.decode', 's': b64}) as List<int>), '你好');

    // Convert.md5 返回原始字节（与 Venera 语义一致），不是 hex 字符串
    String hex(dynamic v) => (v as List<int>)
        .map((e) => e.toRadixString(16).padLeft(2, '0'))
        .join();

    expect(hex(b.call({'op': 'hash', 'alg': 'md5', 's': 'abc'})),
        '900150983cd24fb0d6963f7d28e17f72');
    expect(hex(b.call({'op': 'hash', 'alg': 'sha1', 's': 'abc'})),
        'a9993e364706816aba3e25717850c26c9cd0d89d');
  });

  test('Cookie 存取', () {
    final b = JsBridge();
    b.call({
      'op': 'cookie.set',
      'url': 'https://example.com/a',
      'cookies': [
        {'name': 'sid', 'value': 'xyz', 'domain': 'example.com'}
      ],
    });
    final got = b.call({'op': 'cookie.get', 'url': 'https://example.com/b'}) as List;
    expect(got.length, 1);
    expect(got.first['name'], 'sid');
  });
}
