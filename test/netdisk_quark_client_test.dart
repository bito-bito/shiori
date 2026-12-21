import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shiori/netdisk/netdisk_models.dart';
import 'package:shiori/netdisk/quark_client.dart';

void main() {
  const link = NetdiskLink(
    provider: NetdiskProvider.quark,
    shareId: '4f14aaca111b',
  );

  http.Response jsonResponse(
    Map<String, dynamic> body, {
    int status = 200,
    Map<String, String>? headers,
  }) =>
      http.Response(
        jsonEncode(body),
        status,
        headers: {
          'content-type': 'application/json; charset=utf-8',
          ...?headers,
        },
      );

  test('夸克分享 token + 列表解析', () async {
    late Map<String, dynamic> tokenBody;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/share/sharepage/token')) {
        tokenBody = jsonDecode(request.body) as Map<String, dynamic>;
        return jsonResponse({
          'status': 200,
          'code': 0,
          'data': {
            'stoken': 'tok-123',
            'title': '叹息的亡灵想隐退',
          },
        });
      }
      if (request.url.path.endsWith('/share/sharepage/detail')) {
        expect(request.url.queryParameters['pwd_id'], '4f14aaca111b');
        expect(request.url.queryParameters['stoken'], 'tok-123');
        expect(request.url.queryParameters['pdir_fid'], '0');
        return jsonResponse({
          'status': 200,
          'code': 0,
          'data': {
            'list': [
              {
                'fid': 'folder1',
                'file_name': 'epub',
                'dir': true,
                'size': 0,
                'file_type': 0,
              },
              {
                'fid': 'file1',
                'file_name': 'vol 1.epub',
                'dir': false,
                'size': 1024,
                'file_type': 1,
                'share_fid_token': 'token1',
              },
            ],
          },
        });
      }
      fail('unexpected request ${request.method} ${request.url}');
    });
    final quark = QuarkClient(client: client);
    final share = await quark.fetchShare(link);
    expect(share.title, '叹息的亡灵想隐退');
    expect(share.stoken, 'tok-123');
    expect(tokenBody['pwd_id'], '4f14aaca111b');
    expect(tokenBody['passcode'], '');
    final files = await quark.listFolder(share, pdirFid: '0');
    expect(files, hasLength(2));
    expect(files[0].isDir, isTrue);
    expect(files[1].name, 'vol 1.epub');
    expect(files[1].isEpub, isTrue);
    expect(files[1].token, 'token1');
    expect(files[1].shareId, '4f14aaca111b');
    expect(files[1].stoken, 'tok-123');
  });

  test('夸克下载带登录 Cookie，并合并响应里的新 Cookie', () async {
    late Map<String, dynamic> downloadBody;
    late String sentCookie;
    final client = MockClient((request) async {
      expect(request.url.path, contains('/file/download'));
      sentCookie = request.headers['cookie'] ?? '';
      downloadBody = jsonDecode(request.body) as Map<String, dynamic>;
      return jsonResponse(
        {
          'status': 200,
          'code': 0,
          'data': [
            {
              'file_name': 'vol 1.epub',
              'download_url': 'https://download.example/vol1.epub',
              'size': 1024,
            },
          ],
        },
        headers: {
          'set-cookie':
              '__puus=new-puus; Path=/; Domain=.quark.cn, __pugs=new-pugs; Path=/; Domain=.quark.cn',
        },
      );
    });
    final quark = QuarkClient(client: client);
    final file = NetdiskFile(
      provider: NetdiskProvider.quark,
      id: 'file1',
      name: 'vol 1.epub',
      size: 1024,
      isDir: false,
      token: 'token1',
      shareId: '4f14aaca111b',
      stoken: 'tok-123',
    );
    final result = await quark.downloadFile(file, cookie: '__puus=old; __pus=old');
    expect(sentCookie, contains('__puus=old'));
    expect(downloadBody['pwd_id'], '4f14aaca111b');
    expect(downloadBody['stoken'], 'tok-123');
    expect(downloadBody['fids'], ['file1']);
    expect(downloadBody['fids_token'], ['token1']);
    expect(result.url.toString(), 'https://download.example/vol1.epub');
    expect(result.headers['Cookie'], contains('__puus=new-puus'));
    expect(result.headers['Cookie'], contains('__pugs=new-pugs'));
    expect(result.updatedCookie, contains('__puus=new-puus'));
  });

  test('夸克未登录下载会要求登录', () async {
    final client = MockClient((request) async {
      return jsonResponse(
        {'status': 401, 'code': 31001, 'message': 'require login'},
        status: 401,
      );
    });
    final quark = QuarkClient(client: client);
    final file = NetdiskFile(
      provider: NetdiskProvider.quark,
      id: 'file1',
      name: 'vol 1.epub',
      token: 'token1',
    );
    await expectLater(
      quark.downloadFile(file, cookie: ''),
      throwsA(
        isA<NetdiskImportException>().having(
          (e) => e.loginRequired,
          'loginRequired',
          isTrue,
        ),
      ),
    );
  });

  test('夸克登录校验返回昵称', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/account/info');
      expect(request.headers['cookie'], contains('__puus=abc'));
      return jsonResponse({
        'success': true,
        'data': {'nickname': '测试用户'},
      });
    });
    final nickname = await QuarkClient(client: client).validateLogin('__puus=abc');
    expect(nickname, '测试用户');
  });
}
