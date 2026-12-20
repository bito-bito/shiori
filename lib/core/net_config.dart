import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../store/json_store.dart';

/// 全局网络设置：代理与超时。
///
/// 参考 Kira 的 network_settings（system / manual / direct 三模式，这里先支持
/// 「直连/跟随环境」与「手动代理」两档；SOCKS 暂不实现，Dart 的 HttpClient 只认 HTTP 代理）。
class NetConfig {
  NetConfig._();

  static final NetConfig instance = NetConfig._();

  final _store = JsonStore('network.json');

  bool manualProxy = false;
  String proxyHost = '';
  int proxyPort = 0;
  int timeoutSec = 25;

  bool get hasProxy => manualProxy && proxyHost.trim().isNotEmpty && proxyPort > 0;

  String get summary => hasProxy ? '手动代理 $proxyHost:$proxyPort' : '直连（跟随环境变量）';

  Future<void> load() async {
    final rows = await _store.readList();
    if (rows.isEmpty) return;
    final r = rows.first;
    manualProxy = r['manualProxy'] == true;
    proxyHost = r['proxyHost']?.toString() ?? '';
    proxyPort = int.tryParse('${r['proxyPort']}') ?? 0;
    timeoutSec = int.tryParse('${r['timeoutSec']}') ?? 25;
    if (timeoutSec < 5) timeoutSec = 5;
  }

  Future<void> save() async {
    await _store.writeList([
      {
        'manualProxy': manualProxy,
        'proxyHost': proxyHost.trim(),
        'proxyPort': proxyPort,
        'timeoutSec': timeoutSec,
      }
    ]);
  }

  /// 新建一个 http 客户端。**所有出网的地方都必须用它**，
  /// 否则改了代理只有部分请求生效。
  http.Client createClient() {
    final hc = HttpClient();
    hc.connectionTimeout = Duration(seconds: timeoutSec);
    if (hasProxy) {
      hc.findProxy = (uri) => 'PROXY $proxyHost:$proxyPort';
    } else {
      hc.findProxy = HttpClient.findProxyFromEnvironment;
    }
    return IOClient(hc);
  }

  Duration get timeout => Duration(seconds: timeoutSec);
}
