import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../core/models.dart';
import '../store/json_store.dart';
import 'book_parser.dart';

/// 本地书的元信息（章节正文不放在这里，按章节单独存）。
class LocalBookMeta {
  LocalBookMeta({
    required this.id,
    required this.title,
    required this.fileType,
    required this.fileName,
    required this.filePath,
    required this.assetDir,
    required this.addedAt,
    required this.chapters,
    this.author,
    this.cover,
    this.description,
  });

  final String id;
  final String title;
  final String? author;
  final String? cover;
  final String fileType;
  final String fileName;
  final String filePath;
  final String assetDir;
  final String? description;
  final DateTime addedAt;
  final List<ChapterInfo> chapters;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'author': author,
        'cover': cover,
        'fileType': fileType,
        'fileName': fileName,
        'filePath': filePath,
        'assetDir': assetDir,
        'description': description,
        'addedAt': addedAt.toIso8601String(),
        'chapters': [
          for (final c in chapters) {'id': c.id, 'title': c.title}
        ],
      };

  factory LocalBookMeta.fromJson(Map<String, dynamic> json) {
    final rawChapters = (json['chapters'] as List?) ?? const [];
    final chapters = <ChapterInfo>[];
    for (final raw in rawChapters) {
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      chapters.add(ChapterInfo(
        id: m['id'] as String? ?? 'c${chapters.length}',
        title: m['title'] as String? ?? '',
        index: chapters.length + 1,
      ));
    }
    return LocalBookMeta(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '未命名书籍',
      author: json['author'] as String?,
      cover: json['cover'] as String?,
      fileType: json['fileType'] as String? ?? 'txt',
      fileName: json['fileName'] as String? ?? '',
      filePath: json['filePath'] as String? ?? '',
      assetDir: json['assetDir'] as String? ?? '',
      description: json['description'] as String?,
      addedAt: DateTime.tryParse(json['addedAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      chapters: chapters,
    );
  }
}

/// 本地书库：导入、保存、按章节读取。导入的书独立保存在 App 支持目录的
/// `local_books/` 下，不依赖文件选择器临时给的外部路径。
///
/// 注意：iOS 的数据容器路径在重装/更新后可能变化，所以元信息里的绝对路径
/// 不能当作长期有效的地址。每次启动都会用 `id` 重新定位当前容器里的目录，
/// 章节 JSON 里的插图也优先存相对路径，旧数据则在读取时兜底映射。
class LocalBookStore extends ChangeNotifier {
  LocalBookStore._();

  static final LocalBookStore instance = LocalBookStore._();

  final _metaStore = JsonStore('local_books.json');
  final List<LocalBookMeta> _books = [];
  final Map<String, Future<void>> _repairing = {};
  Directory? _root;
  bool _loaded = false;

  bool get loaded => _loaded;
  List<LocalBookMeta> get books => List.unmodifiable(_books);

  LocalBookMeta? byId(String id) {
    for (final b in _books) {
      if (b.id == id) return b;
    }
    return null;
  }

  Future<void> load() async {
    final rows = await _metaStore.readList();
    final root = await _rootDir();
    final next = <LocalBookMeta>[];
    var changed = false;
    for (final row in rows) {
      final meta = LocalBookMeta.fromJson(row);
      if (meta.id.isEmpty) continue;
      final dir = await _resolveBookDir(meta, root);
      final canonical = _canonicalMeta(meta, dir);
      if (canonical.assetDir != meta.assetDir ||
          canonical.cover != meta.cover ||
          canonical.filePath != meta.filePath) {
        changed = true;
      }
      next.add(canonical);
    }
    _books
      ..clear()
      ..addAll(next);
    _loaded = true;
    notifyListeners();
    if (changed) await _persist();
    _cleanupTempDirs(root);
  }

  Future<Directory> _rootDir() async {
    if (_root != null) return _root!;
    final support = await getApplicationSupportDirectory();
    final dir = Directory('${support.path}/local_books');
    if (!await dir.exists()) await dir.create(recursive: true);
    _root = dir;
    return dir;
  }

  Future<Directory> _resolveBookDir(LocalBookMeta meta, Directory root) async {
    final canonical = Directory('${root.path}/${meta.id}');
    if (await canonical.exists()) return canonical;
    if (meta.assetDir.isNotEmpty) {
      final old = Directory(meta.assetDir);
      if (await old.exists()) return old;
    }
    return canonical;
  }

  LocalBookMeta _canonicalMeta(LocalBookMeta meta, Directory dir) {
    final coverFromDir = _findCoverFile(dir);
    final cover = coverFromDir ??
        (meta.cover != null && File(meta.cover!).existsSync() ? meta.cover : null);
    return LocalBookMeta(
      id: meta.id,
      title: meta.title,
      author: meta.author,
      cover: cover,
      fileType: meta.fileType,
      fileName: meta.fileName,
      filePath: '${dir.path}/original.${meta.fileType}',
      assetDir: dir.path,
      description: meta.description,
      addedAt: meta.addedAt,
      chapters: meta.chapters,
    );
  }

  /// 导入一个 TXT 或 EPUB。相同内容且章节文件完整时直接复用已有记录；
  /// 如果旧记录的文件丢了，会用这次提供的文件重新生成，而不是继续返回坏记录。
  Future<LocalBookMeta> importBook({
    required String fileName,
    required Uint8List bytes,
  }) async {
    final lowerName = fileName.toLowerCase();
    final String ext;
    if (lowerName.endsWith('.txt')) {
      ext = 'txt';
    } else if (lowerName.endsWith('.epub')) {
      ext = 'epub';
    } else {
      throw const FormatException('只支持 TXT 和 EPUB 文件');
    }

    final hash = sha256.convert(bytes).toString();
    final id = 'lb_${hash.substring(0, 16)}';
    final root = await _rootDir();
    final existing = byId(id);

    if (existing != null) {
      final dir = await _resolveBookDir(existing, root);
      final canonical = _canonicalMeta(existing, dir);
      if (await _isIntact(canonical)) {
        _replaceMeta(canonical);
        notifyListeners();
        await _persist();
        return canonical;
      }
    }

    final meta = await _buildAndCommit(
      id: id,
      root: root,
      fileName: fileName,
      ext: ext,
      bytes: bytes,
      addedAt: existing?.addedAt,
    );
    if (existing != null) {
      _replaceMeta(meta);
    } else {
      _books.insert(0, meta);
    }
    notifyListeners();
    await _persist();
    return meta;
  }

  /// 生成到临时目录，成功后再替换正式目录，避免解析失败时把原书弄坏。
  Future<LocalBookMeta> _buildAndCommit({
    required String id,
    required Directory root,
    required String fileName,
    required String ext,
    required Uint8List bytes,
    DateTime? addedAt,
  }) async {
    final tmp = Directory(
      '${root.path}/.tmp_${id}_${DateTime.now().microsecondsSinceEpoch}',
    );
    final target = Directory('${root.path}/$id');
    try {
      await tmp.create(recursive: true);
      await File('${tmp.path}/original.$ext').writeAsBytes(bytes, flush: true);

      final parsed = ext == 'txt'
          ? LocalBookParser.parseTxt(fileName, bytes)
          : LocalBookParser.parseEpub(
              fileName,
              bytes,
              assetDir: tmp.path,
            );
      final chapters = await _writeChapters(tmp, parsed);
      final coverPath = _findCoverFile(tmp);
      final coverFile = coverPath == null
          ? null
          : coverPath.replaceAll('\\', '/').split('/').last;

      if (await target.exists()) await target.delete(recursive: true);
      await tmp.rename(target.path);
      final assetDir = target.path;
      return LocalBookMeta(
        id: id,
        title: parsed.title,
        author: parsed.author,
        cover: coverFile == null ? null : '$assetDir/$coverFile',
        fileType: ext,
        fileName: fileName,
        filePath: '$assetDir/original.$ext',
        assetDir: assetDir,
        description: parsed.description,
        addedAt: addedAt ?? DateTime.now(),
        chapters: chapters,
      );
    } catch (e) {
      try {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      } catch (_) {}
      rethrow;
    }
  }

  Future<List<ChapterInfo>> _writeChapters(
    Directory dir,
    ParsedBook parsed,
  ) async {
    final chapterDir = Directory('${dir.path}/chapters');
    if (!await chapterDir.exists()) await chapterDir.create(recursive: true);
    final chapters = <ChapterInfo>[];
    for (var i = 0; i < parsed.chapters.length; i++) {
      final ch = parsed.chapters[i];
      final cid = 'c$i';
      chapters.add(ChapterInfo(id: cid, title: ch.title, index: i + 1));
      await File('${chapterDir.path}/$cid.json').writeAsString(
        jsonEncode({
          'id': cid,
          'title': ch.title,
          'blocks': [for (final b in ch.blocks) _serializeBlock(b, dir.path)],
        }),
        flush: true,
      );
    }
    return chapters;
  }

  /// 本地插图的路径写成相对本书目录的形式，容器路径变化后还能读。
  /// 远程图片保持 URL。
  Map<String, dynamic> _serializeBlock(Block block, String assetDir) {
    if (block.type != 'img' || block.url == null) return block.toJson();
    final url = block.url!;
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return {'type': 'img', 'text': null, 'url': url};
    }
    final base = assetDir.replaceAll('\\', '/');
    final normalized = url.replaceAll('\\', '/');
    final prefix = base.endsWith('/') ? base : '$base/';
    if (normalized.startsWith(prefix)) {
      return {
        'type': 'img',
        'text': null,
        'url': normalized.substring(prefix.length),
      };
    }
    return block.toJson();
  }

  Future<bool> _isIntact(LocalBookMeta meta) async {
    if (meta.chapters.isEmpty) return false;
    final chapterDir = Directory('${meta.assetDir}/chapters');
    if (!await chapterDir.exists()) return false;
    for (final c in meta.chapters) {
      if (!await File('${chapterDir.path}/${c.id}.json').exists()) return false;
    }
    return true;
  }

  Future<List<Block>> loadChapterBlocks(String id, String chapterId) async {
    final meta = byId(id);
    if (meta == null) throw const FormatException('本地书籍不存在');
    final root = await _rootDir();
    final dir = await _resolveBookDir(meta, root);
    final chapterFile = File('${dir.path}/chapters/$chapterId.json');
    if (!await chapterFile.exists()) {
      // 章节文件丢了：先用之前保留的 original.txt/epub 重建，通常能直接恢复。
      await _repairFromOriginal(id, dir);
      if (!await chapterFile.exists()) {
        throw const FormatException('本地章节文件不存在，请重新导入这本书');
      }
    }

    final raw = jsonDecode(await chapterFile.readAsString());
    if (raw is! Map) return const [];
    final list = raw['blocks'];
    if (list is! List) return const [];
    final blocks = <Block>[];
    for (final item in list) {
      if (item is! Map) continue;
      final b = Block.fromJson(Map<String, dynamic>.from(item));
      if (b.type == 'img' && b.url != null) {
        blocks.add(Block.image(_resolveImageUrl(b.url!, dir)));
      } else {
        blocks.add(b);
      }
    }
    return blocks;
  }

  Future<void> _repairFromOriginal(String id, Directory dir) {
    final running = _repairing[id];
    if (running != null) return running;
    final future = _doRepairFromOriginal(id, dir).whenComplete(() {
      _repairing.remove(id);
    });
    _repairing[id] = future;
    return future;
  }

  Future<void> _doRepairFromOriginal(String id, Directory dir) async {
    final meta = byId(id);
    if (meta == null) throw const FormatException('本地书籍不存在');
    final original = File('${dir.path}/original.${meta.fileType}');
    if (!await original.exists()) {
      throw const FormatException(
        '本地章节文件丢失，且找不到原始文件，请重新导入这本书',
      );
    }
    final bytes = await original.readAsBytes();
    final ParsedBook parsed;
    if (meta.fileType == 'txt') {
      parsed = LocalBookParser.parseTxt(meta.fileName, bytes);
    } else {
      parsed = LocalBookParser.parseEpub(
        meta.fileName,
        bytes,
        assetDir: dir.path,
      );
    }
    final chapterDir = Directory('${dir.path}/chapters');
    if (await chapterDir.exists()) await chapterDir.delete(recursive: true);
    final chapters = await _writeChapters(dir, parsed);

    final newMeta = LocalBookMeta(
      id: meta.id,
      title: parsed.title,
      author: parsed.author,
      cover: _findCoverFile(dir) ?? meta.cover,
      fileType: meta.fileType,
      fileName: meta.fileName,
      filePath: '${dir.path}/original.${meta.fileType}',
      assetDir: dir.path,
      description: parsed.description,
      addedAt: meta.addedAt,
      chapters: chapters,
    );
    _replaceMeta(newMeta);
    notifyListeners();
    await _persist();
  }

  String _resolveImageUrl(String stored, Directory dir) {
    if (stored.startsWith('http://') || stored.startsWith('https://')) {
      return stored;
    }
    if (stored.startsWith('data:')) return stored;
    final normalized = stored.replaceAll('\\', '/');

    // 新格式：img_001.png 这种相对路径。
    final direct = File('${dir.path}/${normalized.split('/').last}');
    // 也支持 chapters 内的相对层级（先尝试完整相对路径）。
    final relative = File('${dir.path}/${normalized.replaceFirst(RegExp(r'^/+'), '')}');
    if (relative.existsSync()) return relative.path;
    if (direct.existsSync()) return direct.path;

    // 旧格式：指向旧容器 / 旧目录的绝对路径。
    final marker = 'local_books/';
    final idx = normalized.lastIndexOf(marker);
    if (idx >= 0) {
      final rest = normalized.substring(idx + marker.length);
      final slash = rest.indexOf('/');
      if (slash > 0) {
        final name = rest.substring(slash + 1);
        final candidate = File('${dir.path}/$name');
        if (candidate.existsSync()) return candidate.path;
      }
    }
    final original = File(stored);
    if (original.existsSync()) return stored;
    return stored;
  }

  /// 提供给封面组件：把已失效的本地路径重新映射到当前容器目录。
  String? resolveLocalAsset(String stored) {
    if (stored.startsWith('http://') || stored.startsWith('https://')) {
      return stored;
    }
    final direct = File(stored);
    if (direct.existsSync()) return stored;
    final root = _root;
    if (root == null) return null;
    final normalized = stored.replaceAll('\\', '/');
    final marker = 'local_books/';
    final idx = normalized.lastIndexOf(marker);
    String? relative;
    if (idx >= 0) {
      relative = normalized.substring(idx + marker.length);
    } else if (!normalized.startsWith('/') && !normalized.contains(':')) {
      relative = normalized;
    }
    if (relative == null) return null;
    final candidate = File('${root.path}/$relative');
    if (candidate.existsSync()) return candidate.path;
    return null;
  }

  List<LocalBookMeta> search(String keyword) {
    final k = keyword.trim().toLowerCase();
    if (k.isEmpty) return const [];
    return [
      for (final b in _books)
        if (b.title.toLowerCase().contains(k) ||
            (b.author ?? '').toLowerCase().contains(k))
          b,
    ];
  }

  void _replaceMeta(LocalBookMeta meta) {
    final i = _books.indexWhere((b) => b.id == meta.id);
    if (i >= 0) {
      _books[i] = meta;
    } else {
      _books.insert(0, meta);
    }
  }

  String? _findCoverFile(Directory dir) {
    try {
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.isNotEmpty
            ? entity.uri.pathSegments.last
            : entity.path;
        if (name.toLowerCase().startsWith('cover.')) return entity.path;
      }
    } catch (_) {}
    return null;
  }

  void _cleanupTempDirs(Directory root) {
    try {
      for (final entity in root.listSync(followLinks: false)) {
        if (entity is! Directory) continue;
        final name = entity.path.replaceAll('\\', '/').split('/').last;
        if (name.startsWith('.tmp_')) {
          try {
            entity.deleteSync(recursive: true);
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  Future<void> _persist() async {
    await _metaStore.writeList([for (final b in _books) b.toJson()]);
  }
}
