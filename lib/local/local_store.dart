import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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
class LocalBookStore extends ChangeNotifier {
  LocalBookStore._();

  static final LocalBookStore instance = LocalBookStore._();

  final _metaStore = JsonStore('local_books.json');
  final List<LocalBookMeta> _books = [];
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
    _books
      ..clear()
      ..addAll(rows.map(LocalBookMeta.fromJson));
    _loaded = true;
    notifyListeners();
  }

  Future<Directory> _rootDir() async {
    if (_root != null) return _root!;
    final support = await getApplicationSupportDirectory();
    final dir = Directory('${support.path}/local_books');
    if (!await dir.exists()) await dir.create(recursive: true);
    _root = dir;
    return dir;
  }

  /// 导入一个 TXT 或 EPUB。相同内容重复导入时直接返回已有记录。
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
    final existing = byId(id);
    if (existing != null) return existing;

    final root = await _rootDir();
    final assetDir = Directory('${root.path}/$id');
    try {
      if (await assetDir.exists()) await assetDir.delete(recursive: true);
      await assetDir.create(recursive: true);

      // 保留原文件，方便以后导出/备份。
      await File('${assetDir.path}/original.$ext').writeAsBytes(bytes);

      final ParsedBook parsed = ext == 'txt'
          ? LocalBookParser.parseTxt(fileName, bytes)
          : LocalBookParser.parseEpub(
              fileName,
              bytes,
              assetDir: assetDir.path,
            );

      final chapterDir = Directory('${assetDir.path}/chapters');
      await chapterDir.create(recursive: true);
      final chapters = <ChapterInfo>[];
      for (var i = 0; i < parsed.chapters.length; i++) {
        final ch = parsed.chapters[i];
        final cid = 'c$i';
        chapters.add(ChapterInfo(id: cid, title: ch.title, index: i + 1));
        await File('${chapterDir.path}/$cid.json').writeAsString(
          jsonEncode({
            'id': cid,
            'title': ch.title,
            'blocks': [for (final b in ch.blocks) b.toJson()],
          }),
          flush: true,
        );
      }

      final meta = LocalBookMeta(
        id: id,
        title: parsed.title,
        author: parsed.author,
        cover: parsed.coverPath,
        fileType: ext,
        fileName: fileName,
        filePath: '${assetDir.path}/original.$ext',
        assetDir: assetDir.path,
        description: parsed.description,
        addedAt: DateTime.now(),
        chapters: chapters,
      );
      _books.insert(0, meta);
      notifyListeners();
      await _persist();
      return meta;
    } catch (e) {
      try {
        if (await assetDir.exists()) await assetDir.delete(recursive: true);
      } catch (_) {}
      rethrow;
    }
  }

  Future<List<Block>> loadChapterBlocks(String id, String chapterId) async {
    final meta = byId(id);
    if (meta == null) throw const FormatException('本地书籍不存在');
    final file = File('${meta.assetDir}/chapters/$chapterId.json');
    if (!await file.exists()) {
      throw const FormatException('本地章节文件不存在');
    }
    final raw = jsonDecode(await file.readAsString());
    if (raw is! Map) return const [];
    final list = raw['blocks'];
    if (list is! List) return const [];
    return [
      for (final b in list)
        if (b is Map) Block.fromJson(Map<String, dynamic>.from(b)),
    ];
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

  Future<void> _persist() async {
    await _metaStore.writeList([for (final b in _books) b.toJson()]);
  }
}
