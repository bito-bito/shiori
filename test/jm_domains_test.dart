import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/runtime/jm_domains.dart';

void main() {
  test('内置当前线路排在源返回线路前面并去重', () {
    final merged = mergeJmDomains(
      ['old.example', 'www.cdnutc.cc'],
      extra: ['www.cdnbtd.net', 'www.cdnutc.cc'],
    );
    expect(merged, ['www.cdnbtd.net', 'www.cdnutc.cc', 'old.example']);
  });

  test('探活先试上次保存的线路，失败后再试其它线路', () async {
    final calls = <String>[];
    final selected = await selectJmWorkingDomain(
      ['a.example', 'b.example', 'c.example'],
      preferred: 'b.example',
      probe: (host) async {
        calls.add(host);
        return host == 'c.example';
      },
    );
    expect(selected, 'c.example');
    expect(calls, ['b.example', 'a.example', 'c.example']);
  });

  test('优先线路可用时不再探测其它线路', () async {
    final calls = <String>[];
    final selected = await selectJmWorkingDomain(
      ['a.example', 'b.example'],
      preferred: 'b.example',
      probe: (host) async {
        calls.add(host);
        return true;
      },
    );
    expect(selected, 'b.example');
    expect(calls, ['b.example']);
  });

  test('全部线路失败时返回 null', () async {
    final selected = await selectJmWorkingDomain(
      ['a.example', 'b.example'],
      probe: (host) async => false,
    );
    expect(selected, isNull);
  });
}
