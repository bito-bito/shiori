import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shiori/netdisk/baidu_client.dart';
import 'package:shiori/netdisk/netdisk_models.dart';

void main() {
  http.Response jsonResponse(
    Map<String, dynamic> body, {
    int status = 200,
  }) =>
      http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  test('百度登录校验和提取码验证', () async {
    final seen = <String>[];
    final client = MockClient((request) async {
      seen.add('${request.method} ${request.url.path}?${request.url.query}');
      if (request.url.path == '/api/gettemplatevariable') {
        return jsonResponse({
          'errno': 0,
          'result': {'uk': '12345'},
        });
      }
      if (request.url.path == '/share/verify') {
        expect(request.body, contains('pwd=ab12'));
        return jsonResponse({'errno': 0, 'randsk': '%2Babc'});
      }
      fail('unexpected ${request.url}');
    });
    final baidu = BaiduClient(client: client);
    expect(await baidu.validateLogin('BDUSS=b; STOKEN=s'), '12345');
    expect(
      await baidu.verifyShare(
        surl: '1share',
        passcode: 'ab12',
        cookie: 'BDUSS=b; STOKEN=s',
      ),
      '%2Babc',
    );
    expect(seen.length, 2);
  });

  test('百度分享列表解析目录和文件', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/rest/2.0/xpan/share');
      expect(request.url.queryParameters['method'], 'list');
      expect(request.url.queryParameters['shorturl'], '1share');
      expect(request.url.queryParameters['root'], '1');
      expect(request.url.queryParameters['dir'], '/');
      expect(request.headers['cookie'], contains('BDCLND=%2Babc'));
      return jsonResponse({
        'errno': 0,
        'title': '叹息的亡灵想隐退',
        'share_id': '90001',
        'uk': '12345',
        'list': [
          {
            'server_filename': 'epub',
            'path': '/epub',
            'isdir': 1,
            'size': 0,
            'fs_id': 111,
          },
          {
            'server_filename': 'vol 1.epub',
            'path': '/vol 1.epub',
            'isdir': '0',
            'size': 1024,
            'fs_id': 222,
          },
        ],
      });
    });
    final baidu = BaiduClient(client: client);
    final listing = await baidu.listFolder(
      surl: '1share',
      dir: '/',
      sekey: '%2Babc',
      cookie: 'BDUSS=b; STOKEN=s',
    );
    expect(listing.title, '叹息的亡灵想隐退');
    expect(listing.files, hasLength(2));
    expect(listing.files[0].isDir, isTrue);
    expect(listing.files[0].id, '/epub');
    expect(listing.files[1].isEpub, isTrue);
    expect(listing.files[1].name, 'vol 1.epub');
    expect(listing.files[1].baiduShareId, '90001');
    expect(listing.files[1].baiduUk, '12345');
  });

  test('百度分享下载会临时转存、取链，并可清理副本', () async {
    var transferred = false;
    var cleanupCalled = false;
    final client = MockClient((request) async {
      if (request.url.path == '/api/gettemplatevariable') {
        return jsonResponse({
          'errno': 0,
          'result': {'bdstoken': 'token-1'},
        });
      }
      if (request.url.path == '/share/transfer') {
        transferred = true;
        expect(request.body, contains('fsidlist='));
        expect(request.url.queryParameters['shareid'], '90001');
        expect(request.url.queryParameters['from'], '12345');
        return jsonResponse({
          'errno': 0,
          'extra': {
            'list': [
              {'to_fs_id': 'new-1', 'to': '/vol 1.epub'},
            ],
          },
        });
      }
      if (request.url.path == '/api/filemetas') {
        expect(request.url.queryParameters['fsids'], '["new-1"]');
        return jsonResponse({
          'errno': 0,
          'info': [
            {'dlink': 'https://download.example/vol1.epub'},
          ],
        });
      }
      if (request.url.path == '/api/filemanager') {
        cleanupCalled = true;
        expect(request.url.queryParameters['opera'], 'delete');
        return jsonResponse({'errno': 0});
      }
      fail('unexpected ${request.method} ${request.url}');
    });
    final file = NetdiskFile(
      provider: NetdiskProvider.baidu,
      id: '222',
      name: 'vol 1.epub',
      size: 1024,
      token: null,
      path: '/vol 1.epub',
      shareId: '1share',
      baiduShareId: '90001',
      baiduUk: '12345',
      baiduSekey: '%2Babc',
    );
    final baidu = BaiduClient(client: client);
    final download = await baidu.downloadFile(file, cookie: 'BDUSS=b; STOKEN=s');
    expect(transferred, isTrue);
    expect(download.url.toString(), 'https://download.example/vol1.epub');
    expect(download.createdPath, '/vol 1.epub');
    expect(download.createdFsId, 'new-1');
    expect(await baidu.deletePath('/vol 1.epub', 'BDUSS=b; STOKEN=s'), isTrue);
    expect(cleanupCalled, isTrue);
  });

  test('百度 list 需要提取码时映射 passwordRequired', () async {
    final client = MockClient((request) async {
      return jsonResponse({'errno': -12});
    });
    await expectLater(
      BaiduClient(client: client).listFolder(
        surl: '1share',
        dir: '/',
        sekey: '',
        cookie: 'BDUSS=b; STOKEN=s',
      ),
      throwsA(
        isA<NetdiskImportException>().having(
          (e) => e.passwordRequired,
          'passwordRequired',
          isTrue,
        ),
      ),
    );
  });
}
