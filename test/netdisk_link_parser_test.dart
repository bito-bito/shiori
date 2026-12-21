import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/netdisk/netdisk_link_parser.dart';
import 'package:shiori/netdisk/netdisk_models.dart';

void main() {
  test('识别百度分享链接、短链参数和提取码', () {
    final link = NetdiskLinkParser.parse(
      'https://pan.baidu.com/s/1AbCdEf?pwd=ab12',
    );
    expect(link.provider, NetdiskProvider.baidu);
    expect(link.shareId, '1AbCdEf');
    expect(link.passcode, 'ab12');

    final init = NetdiskLinkParser.parse(
      '分享：https://pan.baidu.com/share/init?surl=1XyZ99 提取码：7788',
    );
    expect(init.provider, NetdiskProvider.baidu);
    expect(init.shareId, '1XyZ99');
    expect(init.passcode, '7788');
  });

  test('识别夸克分享链接和单独贴出的提取码', () {
    final link = NetdiskLinkParser.parse(
      '叹息的亡灵想隐退：https://pan.quark.cn/s/4f14aaca111b',
    );
    expect(link.provider, NetdiskProvider.quark);
    expect(link.shareId, '4f14aaca111b');
    expect(link.passcode, isEmpty);

    final withCode = NetdiskLinkParser.parse(
      'https://pan.quark.cn/s/abcDEF123 密码: k9x2',
    );
    expect(withCode.shareId, 'abcDEF123');
    expect(withCode.passcode, 'k9x2');
  });

  test('没有支持的分享链接时给出错误', () {
    expect(
      () => NetdiskLinkParser.parse('https://example.com/file'),
      throwsA(isA<NetdiskImportException>()),
    );
  });
}
