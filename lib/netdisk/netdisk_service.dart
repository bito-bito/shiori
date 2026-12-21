import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../core/net_config.dart';
import 'baidu_client.dart';
import 'netdisk_account_store.dart';
import 'netdisk_models.dart';
import 'quark_client.dart';

/// 把网盘分享（百度/夸克）解析成可下载的 TXT/EPUB，并负责下载取字节。
class NetdiskService {
  NetdiskService({
    QuarkClient? quark,
    BaiduClient? baidu,
    NetdiskAccountStore? accounts,
    http.Client? httpClient,
  })  : _quark = quark ?? QuarkClient(client: httpClient),
        _baidu = baidu ?? BaiduClient(client: httpClient),
        _accounts = accounts ?? NetdiskAccountStore.instance,
        _httpClient = httpClient;

  final QuarkClient _quark;
  final BaiduClient _baidu;
  final NetdiskAccountStore _accounts;
  final http.Client? _httpClient;

  static const maxFolders = 80;
  static const maxBooks = 250;
  static const maxDepth = 7;
  static const maxDownloadBytes = 200 * 1024 * 1024;

  static final _skipFolder = RegExp(
    r'^(插图|插圖|图片|圖片|封面|cover|images?|screenshots?|壁纸)$',
    caseSensitive: false,
  );

  Future<String> validateLogin(NetdiskProvider provider, String cookie) async {
    switch (provider) {
      case NetdiskProvider.quark:
        return _quark.validateLogin(cookie);
      case NetdiskProvider.baidu:
        return _baidu.validateLogin(cookie);
    }
  }

  Future<NetdiskScanResult> scan(
    NetdiskLink link, {
    String? cookieOverride,
  }) async {
    final cookie = cookieOverride ?? _accounts.cookie(link.provider);
    switch (link.provider) {
      case NetdiskProvider.quark:
        return _scanQuark(link, cookie);
      case NetdiskProvider.baidu:
        return _scanBaidu(link, cookie);
    }
  }

  Future<NetdiskScanResult> _scanQuark(
    NetdiskLink link,
    String cookie,
  ) async {
    final share = await _quark.fetchShare(
      link,
      cookie: cookie.isEmpty ? null : cookie,
    );
    final books = <NetdiskFile>[];
    final queue = Queue<({String fid, String folder, int depth})>()
      ..add((fid: '0', folder: '', depth: 0));
    var folders = 0;
    var ignored = 0;
    var truncated = false;
    while (queue.isNotEmpty) {
      if (folders >= maxFolders || books.length >= maxBooks) {
        truncated = true;
        break;
      }
      final current = queue.removeFirst();
      folders++;
      final items = await _quark.listFolder(
        share,
        pdirFid: current.fid,
        folder: current.folder,
        cookie: cookie.isEmpty ? null : cookie,
      );
      for (final item in items) {
        if (item.isDir) {
          final name = item.name.trim();
          if (current.depth < maxDepth && !_skipFolder.hasMatch(name)) {
            queue.add((
              fid: item.id,
              folder: current.folder.isEmpty
                  ? name
                  : '${current.folder} / $name',
              depth: current.depth + 1,
            ));
          }
        } else if (item.isReadableBook) {
          books.add(item);
          if (books.length >= maxBooks) {
            truncated = true;
            break;
          }
        } else {
          ignored++;
        }
      }
    }
    return NetdiskScanResult(
      provider: NetdiskProvider.quark,
      title: share.title,
      files: books,
      ignored: ignored,
      foldersVisited: folders,
      truncated: truncated,
    );
  }

  Future<NetdiskScanResult> _scanBaidu(
    NetdiskLink link,
    String cookie,
  ) async {
    bool loginError(NetdiskImportException e) => e.loginRequired;
    var sekey = '';
    if (link.passcode.trim().isNotEmpty) {
      sekey = await _baidu.verifyShare(
        surl: link.shareId,
        passcode: link.passcode,
        cookie: cookie,
      );
    }
    BaiduListing root;
    try {
      root = await _baidu.listFolder(
        surl: link.shareId,
        dir: '/',
        sekey: sekey,
        cookie: cookie,
      );
    } on NetdiskImportException catch (e) {
      if (loginError(e) && cookie.trim().isEmpty) {
        throw const NetdiskImportException(
          '百度分享下载需要登录，请先登录百度网盘',
          loginRequired: true,
        );
      }
      rethrow;
    }
    final books = <NetdiskFile>[];
    final queue = Queue<({String dir, String folder, int depth})>();
    var folders = 1;
    var ignored = 0;
    var truncated = false;
    void collect(List<NetdiskFile> items, int depth) {
      for (final item in items) {
        if (item.isDir) {
          final name = item.name.trim();
          if (depth < maxDepth && !_skipFolder.hasMatch(name)) {
            final dir = item.path ?? '';
            if (dir.isNotEmpty) {
              queue.add((
                dir: dir,
                folder: _childFolder(item.folder, name),
                depth: depth + 1,
              ));
            }
          }
        } else if (item.isReadableBook) {
          books.add(item);
          if (books.length >= maxBooks) {
            truncated = true;
            break;
          }
        } else {
          ignored++;
        }
      }
    }

    collect(root.files, 0);
    while (queue.isNotEmpty) {
      if (folders >= maxFolders || books.length >= maxBooks) {
        truncated = true;
        break;
      }
      final current = queue.removeFirst();
      folders++;
      final listing = await _baidu.listFolder(
        surl: link.shareId,
        dir: current.dir,
        sekey: sekey,
        cookie: cookie,
        shareId: root.shareId,
        uk: root.uk,
        folder: current.folder,
      );
      collect(listing.files, current.depth);
    }
    return NetdiskScanResult(
      provider: NetdiskProvider.baidu,
      title: root.title.isEmpty ? '百度分享' : root.title,
      files: books,
      ignored: ignored,
      foldersVisited: folders,
      truncated: truncated,
    );
  }

  static String _childFolder(String parent, String name) =>
      parent.isEmpty ? name : '$parent / $name';

  Future<Uint8List> downloadFile(
    NetdiskFile file, {
    String? cookieOverride,
    void Function(int received, int total)? onProgress,
    void Function(String message)? onWarning,
  }) async {
    final cookie = cookieOverride ?? _accounts.cookie(file.provider);
    if (cookie.trim().isEmpty) {
      throw NetdiskImportException(
        '${file.provider.label}下载需要登录，请先登录',
        loginRequired: true,
      );
    }
    switch (file.provider) {
      case NetdiskProvider.quark:
        final download = await _quark.downloadFile(file, cookie: cookie);
        if (download.updatedCookie != null &&
            download.updatedCookie!.trim().isNotEmpty) {
          await _accounts.updateCookie(
            NetdiskProvider.quark,
            download.updatedCookie!,
          );
        }
        return _fetchBytes(download, onProgress: onProgress);
      case NetdiskProvider.baidu:
        final download = await _baidu.downloadFile(file, cookie: cookie);
        final createdPath = download.createdPath;
        try {
          return await _fetchBytes(download, onProgress: onProgress);
        } finally {
          if (createdPath != null && createdPath.isNotEmpty) {
            final ok = await _baidu.deletePath(createdPath, cookie);
            if (!ok) {
              onWarning?.call('百度临时转存副本清理失败：$createdPath');
            }
          }
        }
    }
  }

  Future<Uint8List> _fetchBytes(
    NetdiskDownload download, {
    void Function(int received, int total)? onProgress,
  }) async {
    final client = _httpClient ?? NetConfig.instance.createClient();
    final owns = _httpClient == null;
    try {
      final request = http.Request('GET', download.url)
        ..headers.addAll(download.headers);
      final response = await client.send(request).timeout(
            NetConfig.instance.timeout,
          );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw NetdiskImportException(
          '下载文件失败（HTTP ${response.statusCode}）',
        );
      }
      final total = response.contentLength ?? 0;
      if (total > maxDownloadBytes) {
        throw const NetdiskImportException('文件超过 200MB，暂不支持导入');
      }
      final builder = BytesBuilder(copy: false);
      var received = 0;
      await for (final chunk in response.stream) {
        received += chunk.length;
        if (received > maxDownloadBytes) {
          throw const NetdiskImportException('文件超过 200MB，暂不支持导入');
        }
        builder.add(chunk);
        onProgress?.call(received, total);
      }
      return builder.takeBytes();
    } on NetdiskImportException {
      rethrow;
    } on TimeoutException {
      throw const NetdiskImportException('下载文件超时，请检查网络或代理');
    } on SocketException {
      throw const NetdiskImportException('下载文件失败，请检查网络或代理');
    } catch (e) {
      throw NetdiskImportException('下载文件失败：$e');
    } finally {
      if (owns) client.close();
    }
  }
}
