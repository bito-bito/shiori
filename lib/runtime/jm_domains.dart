import 'dart:async';

import '../core/net_config.dart';

/// 最近一次确认可用的禁漫接口线路。
///
/// 禁漫源会从 BytePlus 动态拉取线路表；如果这次拉取被国内网络拦截，
/// 源会退回旧线路。这里额外保留一份当前线路作为兜底，启动时和源返回的
/// 线路一起探活，选择一个真正能用的。
const List<String> jmBackupApiDomains = [
  'www.cdnbtd.net',
  'www.cdnutc.cc',
  'www.cdngwc.net',
  'www.cdngwc.club',
  'www.cdnbtd.me',
];

const _probeTimeout = Duration(seconds: 5);

const _probeHeaders = {
  'Accept': '*/*',
  'Accept-Language': 'zh-CN,zh;q=0.9',
  'User-Agent':
      'Mozilla/5.0 (Linux; Android 10; K; wv) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Version/4.0 Chrome/130.0.0.0 Mobile Safari/537.36',
  'X-Requested-With': 'com.example.app',
  'Origin': 'https://localhost',
  'Referer': 'https://localhost/',
};

String? _cleanHost(String raw) {
  final h = raw.trim();
  if (h.isEmpty) return null;
  if (h.contains('://')) {
    final uri = Uri.tryParse(h);
    final host = uri?.host ?? '';
    return host.isEmpty ? null : host.toLowerCase();
  }
  if (h.contains('/') || h.contains(RegExp(r'\s'))) return null;
  return h.toLowerCase();
}

/// 合并线路并去重：App 内置的当前线路优先，再补充源返回的其它线路。
///
/// 国内网络下源自己的线路表刷新可能失败，会退回旧线路；把当前线路放在
/// 前面可以让首次探活更快找到可用线路。
List<String> mergeJmDomains(
  Iterable<String> sourceDomains, {
  Iterable<String> extra = jmBackupApiDomains,
}) {
  final out = <String>[];
  final seen = <String>{};
  for (final raw in [...extra, ...sourceDomains]) {
    final host = _cleanHost(raw);
    if (host != null && seen.add(host)) out.add(host);
  }
  return out;
}

/// 只发一个匿名请求，判断线路是否能连到禁漫 API。
///
/// 能通的线路会很快返回 `200 application/json`，内容可能是未登录的 401 JSON；
/// 被墙/超时的线路则抛超时或返回 Cloudflare HTML。不需要账号和 Token。
Future<bool> probeJmApiHost(
  String host, {
  Duration timeout = _probeTimeout,
}) async {
  final client = NetConfig.instance.createClient();
  try {
    final res = await client
        .get(
          Uri.https(host, '/search', {
            'search_query': 'shiori_probe',
            'o': 'mr',
          }),
          headers: _probeHeaders,
        )
        .timeout(timeout);
    if (res.statusCode != 200) return false;
    final contentType = (res.headers['content-type'] ?? '').toLowerCase();
    if (!contentType.contains('json')) return false;
    final body = res.body;
    return body.contains('"code"') || body.contains('"data"');
  } catch (_) {
    return false;
  } finally {
    client.close();
  }
}

/// 按顺序寻找第一条可用线路，优先尝试 [preferred]。
Future<String?> selectJmWorkingDomain(
  List<String> domains, {
  String? preferred,
  Future<bool> Function(String host)? probe,
}) async {
  final ordered = <String>[];
  if (preferred != null) ordered.add(preferred);
  for (final domain in domains) {
    if (domain != preferred) ordered.add(domain);
  }
  final test = probe ?? probeJmApiHost;
  for (final host in ordered) {
    if (await test(host)) return host;
  }
  return null;
}
