import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../core/net_config.dart';
import '../store/json_store.dart';

/// 源仓库里的一个条目（尚未安装）。
class RemoteSource {
  RemoteSource({
    required this.name,
    required this.key,
    required this.version,
    this.fileName,
    this.url,
    this.description,
    this.repoUrl = '',
  });

  final String name;
  final String key;
  final String version;
  final String? fileName;
  final String? url;
  final String? description;
  final String repoUrl;

  /// 根据仓库地址解析出脚本的绝对地址。
  String? resolveUrl() {
    if (url != null && url!.isNotEmpty) return url;
    if (fileName == null || fileName!.isEmpty) return null;
    if (repoUrl.isEmpty) return null;
    final base = repoUrl.substring(0, repoUrl.lastIndexOf('/') + 1);
    return '$base$fileName';
  }

  static RemoteSource? fromJson(Map<String, dynamic> j, String repoUrl) {
    final name = j['name']?.toString();
    final key = (j['key'] ?? j['name'])?.toString();
    if (name == null || key == null) return null;
    return RemoteSource(
      name: name,
      key: key,
      version: j['version']?.toString() ?? '0',
      fileName: j['filename']?.toString() ?? j['fileName']?.toString(),
      url: j['url']?.toString(),
      description: j['description']?.toString(),
      repoUrl: repoUrl,
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'key': key,
        'version': version,
        'fileName': fileName,
        'url': url,
        'description': description,
        'repoUrl': repoUrl,
      };

  static RemoteSource fromStoredJson(Map<String, dynamic> j) => RemoteSource(
        name: j['name'] as String? ?? '?',
        key: j['key'] as String? ?? '?',
        version: j['version'] as String? ?? '0',
        fileName: j['fileName'] as String?,
        url: j['url'] as String?,
        description: j['description'] as String?,
        repoUrl: j['repoUrl'] as String? ?? '',
      );
}

/// 自定义源管理：仓库地址、可用列表、下载缓存。
///
/// 目前只负责"拿到脚本并存到本地"；执行由 M2 的 JS 运行时接管。
class SourceRepos extends ChangeNotifier {
  SourceRepos._();

  static final SourceRepos instance = SourceRepos._();

  final _reposStore = JsonStore('repos.json');
  final _installedStore = JsonStore('installed_sources.json');

  final List<String> _repos = [];
  final Map<String, List<RemoteSource>> _available = {};
  final Map<String, RemoteSource> _installed = {};
  final Set<String> _loading = {};
  String? _error;

  List<String> get repos => List.unmodifiable(_repos);
  List<RemoteSource> get installed => _installed.values.toList();
  String? get error => _error;
  bool isLoading(String repo) => _loading.contains(repo);

  List<RemoteSource> availableOf(String repo) => _available[repo] ?? const [];

  bool isInstalled(String key) => _installed.containsKey(key);

  Future<void> load() async {
    final rows = await _reposStore.readList();
    _repos
      ..clear()
      ..addAll(rows.map((e) => e['url']?.toString() ?? '').where((e) => e.isNotEmpty));

    final inst = await _installedStore.readList();
    _installed.clear();
    for (final r in inst) {
      final s = RemoteSource.fromStoredJson(r);
      _installed[s.key] = s;
    }
    notifyListeners();
    for (final r in _repos) {
      // 后台刷新，不阻塞启动
      unawaited(refresh(r));
    }
  }

  Future<void> addRepo(String url) async {
    final u = url.trim();
    if (u.isEmpty) return;
    if (!u.startsWith('http')) {
      _error = '地址要以 http(s) 开头';
      notifyListeners();
      return;
    }
    if (_repos.contains(u)) return;
    _repos.add(u);
    notifyListeners();
    await _persistRepos();
    await refresh(u);
  }

  Future<void> removeRepo(String url) async {
    _repos.remove(url);
    _available.remove(url);
    notifyListeners();
    await _persistRepos();
  }

  Future<void> refresh(String url) async {
    _loading.add(url);
    _error = null;
    notifyListeners();
    try {
      final res = await NetConfig.instance
          .createClient()
          .get(Uri.parse(url), headers: {'User-Agent': 'Shiori/0.5'})
          .timeout(NetConfig.instance.timeout);
      if (res.statusCode >= 400) throw Exception('HTTP ${res.statusCode}');
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! List) throw Exception('返回不是数组');
      final list = <RemoteSource>[];
      for (final e in decoded) {
        if (e is Map) {
          final s = RemoteSource.fromJson(e.cast<String, dynamic>(), url);
          if (s != null) list.add(s);
        }
      }
      _available[url] = list;
    } catch (e) {
      _error = '拉取失败：$e';
      _available[url] = _available[url] ?? const [];
    } finally {
      _loading.remove(url);
      notifyListeners();
    }
  }

  /// 下载脚本到本地。返回是否成功。
  Future<bool> install(RemoteSource s) async {
    final target = s.resolveUrl();
    if (target == null) {
      _error = '这个源没给下载地址';
      notifyListeners();
      return false;
    }
    try {
      final res = await NetConfig.instance
          .createClient()
          .get(Uri.parse(target), headers: {'User-Agent': 'Shiori/0.5'})
          .timeout(NetConfig.instance.timeout);
      if (res.statusCode >= 400) throw Exception('HTTP ${res.statusCode}');
      final text = utf8.decode(res.bodyBytes, allowMalformed: true);
      if (text.trim().isEmpty) throw Exception('下载到的内容是空的');
      if (!text.contains('ComicSource')) throw Exception('内容不像 Venera 源');
      final f = await _scriptFile(s.key);
      await f.writeAsString(text);
      // 立刻回读一次，确认真的落盘了（iOS 上写失败常常是静默的）
      final back = await f.readAsString();
      if (back.length != text.length) throw Exception('写入校验失败');
      _installed[s.key] = s;
      await _persistInstalled();
      _error = null;
      notifyListeners();
      return true;
    } catch (e) {
      _error = '安装失败：$e';
    }
    notifyListeners();
    return false;
  }

  /// 脚本是否已落盘、有多大。null 表示缺失。
  Future<int?> scriptSize(String key) async {
    try {
      final f = await _scriptFile(key);
      if (!await f.exists()) return null;
      return await f.length();
    } catch (_) {
      return null;
    }
  }

  /// 脚本的绝对路径，出错时展示给用户，方便排查。
  Future<String> scriptPath(String key) async {
    try {
      return (await _scriptFile(key)).path;
    } catch (e) {
      return '（无法获取路径：$e）';
    }
  }

  /// 直接写入一段脚本（粘贴导入，绕开网络）。
  Future<bool> importScript(String key, String name, String script) async {
    try {
      final f = await _scriptFile(key);
      await f.writeAsString(script);
      _installed[key] = RemoteSource(
        name: name,
        key: key,
        version: 'local',
        repoUrl: '',
      );
      await _persistInstalled();
      notifyListeners();
      return true;
    } catch (e) {
      _error = '导入失败：$e';
      notifyListeners();
      return false;
    }
  }

  Future<void> uninstall(String key) async {
    _installed.remove(key);
    try {
      final f = await _scriptFile(key);
      if (await f.exists()) await f.delete();
    } catch (_) {}
    await _persistInstalled();
    notifyListeners();
  }

  /// 读取已安装源的脚本内容。
  Future<String?> scriptOf(String key) async {
    try {
      final f = await _scriptFile(key);
      if (!await f.exists()) return null;
      return await f.readAsString();
    } catch (_) {
      return null;
    }
  }

  Future<File> _scriptFile(String key) async {
    final dir = await getApplicationSupportDirectory();
    final d = Directory('${dir.path}/js_sources');
    if (!await d.exists()) await d.create(recursive: true);
    return File('${d.path}/$key.js');
  }

  Future<void> _persistRepos() async {
    await _reposStore.writeList([for (final r in _repos) {'url': r}]);
  }

  Future<void> _persistInstalled() async {
    await _installedStore.writeList([for (final s in _installed.values) s.toJson()]);
  }
}

void unawaited(Future<void> f) {}
