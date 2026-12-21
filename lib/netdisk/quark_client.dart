import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../core/net_config.dart';
import 'netdisk_models.dart';

/// 夸克网盘分享与下载接口（Cookie 登录）。
class QuarkClient {
  QuarkClient({http.Client? client}) : _client = client;

  final http.Client? _client;

  static const _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) quark-cloud-drive/2.5.20 Chrome/100.0.4896.160 '
      'Electron/18.3.5.12-a038f7b798 Safari/537.36 Channel/pckk_other_ch';

  static const _base = 'https://drive-pc.quark.cn/1/clouddrive';

  Future<NetdiskShare> fetchShare(NetdiskLink link, {String? cookie}) async {
    final res = await _post(
      Uri.parse('$_base/share/sharepage/token?pr=ucpro&fr=pc'),
      {
        'pwd_id': link.shareId,
        'passcode': link.passcode,
        'support_visit_limit_private_share': true,
      },
      cookie: cookie,
    );
    final map = _decode(res, '夸克分享解析');
    final data = map['data'];
    if (data is! Map) {
      throw const NetdiskImportException('夸克分享返回缺少数据');
    }
    final stoken = '${data['stoken'] ?? ''}'.trim();
    if (stoken.isEmpty) {
      throw const NetdiskImportException('夸克没有返回分享访问令牌');
    }
    return NetdiskShare(
      provider: NetdiskProvider.quark,
      title: '${data['title'] ?? '夸克分享'}',
      shortId: link.shareId,
      stoken: stoken,
    );
  }

  Future<List<NetdiskFile>> listFolder(
    NetdiskShare share, {
    required String pdirFid,
    String folder = '',
    String? cookie,
  }) async {
    final stoken = share.stoken ?? '';
    final items = <NetdiskFile>[];
    for (var page = 1; page <= 20; page++) {
      final uri = Uri.parse('$_base/share/sharepage/detail').replace(
        queryParameters: {
          'pr': 'ucpro',
          'fr': 'pc',
          'pwd_id': share.shortId,
          'stoken': stoken,
          'pdir_fid': pdirFid,
          'ver': '2',
          'force': '0',
          '_page': '$page',
          '_size': '100',
          '_fetch_banner': '0',
          '_fetch_share': '0',
          'fetch_relate_conversation': '0',
          '_fetch_total': '1',
          '_sort': 'file_type:asc,file_name:asc',
        },
      );
      final res = await _get(uri, cookie: cookie);
      final map = _decode(res, '夸克分享文件列表');
      final data = map['data'];
      if (data is! Map) {
        throw const NetdiskImportException('夸克分享文件列表缺少数据');
      }
      final list = data['list'];
      if (list is! List) break;
      for (final raw in list) {
        if (raw is! Map) continue;
        final fid = '${raw['fid'] ?? ''}'.trim();
        if (fid.isEmpty) continue;
        final isDir = raw['dir'] == true;
        items.add(NetdiskFile(
          provider: NetdiskProvider.quark,
          id: fid,
          name: '${raw['file_name'] ?? raw['fname'] ?? ''}',
          size: int.tryParse('${raw['size'] ?? 0}') ?? 0,
          isDir: isDir,
          token: '${raw['share_fid_token'] ?? raw['fid_token'] ?? ''}',
          folder: folder,
          shareId: share.shortId,
          stoken: stoken,
        ));
      }
      if (list.length < 100) break;
    }
    return items;
  }

  Future<NetdiskDownload> downloadFile(
    NetdiskFile file, {
    required String cookie,
  }) async {
    if (cookie.trim().isEmpty) {
      throw const NetdiskImportException(
        '夸克下载需要登录，请先登录夸克网盘',
        loginRequired: true,
      );
    }
    final res = await _post(
      Uri.parse('$_base/file/download?pr=ucpro&fr=pc&sys=win32&ve=3.23.2'),
      {
        'fids': [file.id],
        'fids_token': [file.token ?? ''],
        'pwd_id': file.shareId ?? '',
        'stoken': file.stoken ?? '',
        'speedup_session': '',
        'token': '',
      },
      cookie: cookie,
    );
    final map = _decode(res, '夸克取下载地址');
    final data = map['data'];
    if (data is! List || data.isEmpty || data.first is! Map) {
      throw const NetdiskImportException('夸克没有返回下载地址');
    }
    final first = data.first as Map;
    final url = '${first['download_url'] ?? ''}'.trim();
    if (url.isEmpty) {
      throw const NetdiskImportException('夸克没有返回下载地址');
    }
    final updated = mergeSetCookies(
      cookie,
      res.headers['set-cookie'],
      const {'__pugs', '__puus', '__pus'},
    );
    return NetdiskDownload(
      url: Uri.parse(url),
      headers: {
        'User-Agent': _ua,
        'Referer': 'https://pan.quark.cn/',
        'Cookie': updated,
      },
      updatedCookie: updated,
    );
  }

  /// 校验登录 Cookie，返回昵称（可能为空）。失败抛 loginRequired。
  Future<String> validateLogin(String cookie) async {
    final clean = sanitizeCookieHeader(cookie);
    if (clean.isEmpty) {
      throw const NetdiskImportException(
        '还没有登录夸克网盘',
        loginRequired: true,
      );
    }
    final res = await _get(
      Uri.parse('https://pan.quark.cn/account/info'),
      cookie: clean,
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw const NetdiskImportException(
        '夸克登录状态无效，请重新登录',
        loginRequired: true,
      );
    }
    Map<String, dynamic>? map;
    try {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is Map) map = decoded.cast<String, dynamic>();
    } catch (_) {}
    if (map == null) {
      throw const NetdiskImportException(
        '夸克登录状态无法确认，请重新登录',
        loginRequired: true,
      );
    }
    final ok = map['success'] == true ||
        (map['status'] == 200 && (map['code'] == 0 || map['code'] == '0'));
    if (!ok) {
      throw const NetdiskImportException(
        '夸克登录状态已失效，请重新登录',
        loginRequired: true,
      );
    }
    final data = map['data'];
    if (data is Map) return '${data['nickname'] ?? ''}'.trim();
    return '';
  }

  Future<http.Response> _send(
    Future<http.Response> Function(http.Client client) call,
  ) async {
    final client = _client ?? NetConfig.instance.createClient();
    final ownsClient = _client == null;
    try {
      return await call(client).timeout(NetConfig.instance.timeout);
    } on TimeoutException {
      throw const NetdiskImportException('夸克请求超时，请检查网络或代理');
    } on NetdiskImportException {
      rethrow;
    } on SocketException {
      throw const NetdiskImportException('连接夸克失败，请检查网络或代理');
    } catch (e) {
      throw NetdiskImportException('夸克请求失败：$e');
    } finally {
      if (ownsClient) client.close();
    }
  }

  Future<http.Response> _get(Uri uri, {String? cookie}) => _send(
        (client) => client.get(uri, headers: _headers(cookie)),
      );

  Future<http.Response> _post(
    Uri uri,
    Map<String, dynamic> body, {
    String? cookie,
  }) =>
      _send(
        (client) => client.post(
          uri,
          headers: {
            ..._headers(cookie),
            'Content-Type': 'application/json',
          },
          body: jsonEncode(body),
        ),
      );

  Map<String, String> _headers(String? cookie) => {
        'User-Agent': _ua,
        'Accept': 'application/json, text/plain, */*',
        'Origin': 'https://pan.quark.cn',
        'Referer': 'https://pan.quark.cn/',
        if (cookie != null && cookie.trim().isNotEmpty) 'Cookie': cookie.trim(),
      };

  Map<String, dynamic> _decode(http.Response res, String operation) {
    Map<String, dynamic>? map;
    try {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is Map) map = decoded.cast<String, dynamic>();
    } catch (_) {}
    if (map == null) {
      if (res.statusCode == 401 || res.statusCode == 403) {
        throw const NetdiskImportException(
          '夸克登录已失效，请重新登录',
          loginRequired: true,
        );
      }
      throw NetdiskImportException(
        '$operation失败（HTTP ${res.statusCode}）',
      );
    }
    final code = int.tryParse('${map['code'] ?? 0}') ?? 0;
    final status = int.tryParse('${map['status'] ?? 0}') ?? 0;
    final message = '${map['message'] ?? map['msg'] ?? ''}'.trim();
    if (status == 401 ||
        code == 31001 ||
        code == 20002 ||
        code == 14001 && message.toLowerCase().contains('login')) {
      throw const NetdiskImportException(
        '夸克登录已失效，请重新登录',
        loginRequired: true,
      );
    }
    if (code == 41008 || code == 41007 || code == 41009 || code == 24000) {
      throw NetdiskImportException(
        message.isEmpty ? '夸克分享需要提取码或提取码错误' : message,
        passwordRequired: true,
      );
    }
    if (code != 0 || (status != 0 && status != 200)) {
      throw NetdiskImportException(
        message.isEmpty ? '$operation失败（code $code）' : message,
      );
    }
    return map;
  }
}
