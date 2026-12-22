import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../core/models.dart';
import '../ui/widgets/comic_image_provider.dart';
import 'json_store.dart';

typedef ImageBytesFetcher =
    Future<Uint8List> Function(String url, ComicImageConfig? config);

class _DownloadCancelled implements Exception {
  const _DownloadCancelled();
}

/// 一话离线缓存。图片字段只保存相对文件名，加载时按当前应用目录解析。
class ChapterCacheEntry {
  const ChapterCacheEntry({
    required this.sourceKey,
    required this.detailId,
    required this.chapterId,
    required this.workTitle,
    required this.chapterTitle,
    required this.kind,
    required this.chapterIndex,
    required this.downloadedAt,
    this.chapterGroup,
    this.author,
    this.cover,
    this.coverFile,
    this.pageFiles = const [],
    this.imageFiles = const {},
    this.blocksFile,
    this.byteSize = 0,
  });

  final String sourceKey;
  final String detailId;
  final String chapterId;
  final String workTitle;
  final String chapterTitle;
  final String kind;
  final double chapterIndex;
  final DateTime downloadedAt;
  final String? chapterGroup;
  final String? author;
  final String? cover;
  final String? coverFile;
  final List<String> pageFiles;
  final Map<String, String> imageFiles;
  final String? blocksFile;
  final int byteSize;

  String get uid => '$sourceKey::$detailId::$chapterId';
  String get workUid => '$sourceKey::$detailId';
  bool get isComic => kind == 'comic';

  ChapterInfo get chapterInfo => ChapterInfo(
    id: chapterId,
    title: chapterTitle,
    index: chapterIndex,
    group: chapterGroup,
  );

  Map<String, dynamic> toJson() => {
    'sourceKey': sourceKey,
    'detailId': detailId,
    'chapterId': chapterId,
    'workTitle': workTitle,
    'chapterTitle': chapterTitle,
    'kind': kind,
    'chapterIndex': chapterIndex,
    'downloadedAt': downloadedAt.toIso8601String(),
    'chapterGroup': chapterGroup,
    'author': author,
    'cover': cover,
    'coverFile': coverFile,
    'pageFiles': pageFiles,
    'imageFiles': imageFiles,
    'blocksFile': blocksFile,
    'byteSize': byteSize,
  };

  factory ChapterCacheEntry.fromJson(Map<String, dynamic> json) {
    final pages = <String>[];
    final rawPages = json['pageFiles'];
    if (rawPages is List) {
      pages.addAll(rawPages.map((e) => '$e'));
    }
    final images = <String, String>{};
    final rawImages = json['imageFiles'];
    if (rawImages is Map) {
      rawImages.forEach((k, v) => images['$k'] = '$v');
    }
    final rawDate = json['downloadedAt']?.toString() ?? '';
    return ChapterCacheEntry(
      sourceKey: '${json['sourceKey'] ?? ''}',
      detailId: '${json['detailId'] ?? ''}',
      chapterId: '${json['chapterId'] ?? ''}',
      workTitle: '${json['workTitle'] ?? ''}',
      chapterTitle: '${json['chapterTitle'] ?? ''}',
      kind: '${json['kind'] ?? 'comic'}',
      chapterIndex: (json['chapterIndex'] as num?)?.toDouble() ?? 0,
      downloadedAt:
          DateTime.tryParse(rawDate) ?? DateTime.fromMillisecondsSinceEpoch(0),
      chapterGroup: json['chapterGroup']?.toString(),
      author: json['author']?.toString(),
      cover: json['cover']?.toString(),
      coverFile: json['coverFile']?.toString(),
      pageFiles: pages,
      imageFiles: images,
      blocksFile: json['blocksFile']?.toString(),
      byteSize: (json['byteSize'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 整话离线缓存：漫画保存每页图片，小说保存正文并尽量缓存插图。
class ChapterCacheStore extends ChangeNotifier {
  ChapterCacheStore._();

  static final ChapterCacheStore instance = ChapterCacheStore._();

  final _store = JsonStore('chapter_cache.json');
  final List<ChapterCacheEntry> _entries = [];
  bool _loaded = false;

  List<ChapterCacheEntry> get entries => List.unmodifiable(_entries);
  bool get loaded => _loaded;
  bool get isEmpty => _entries.isEmpty;

  Future<void> load() async {
    final rows = await _store.readList();
    _entries
      ..clear()
      ..addAll(rows.map(ChapterCacheEntry.fromJson));
    _loaded = true;
    notifyListeners();
  }

  ChapterCacheEntry? find(String sourceKey, String detailId, String chapterId) {
    final uid = '$sourceKey::$detailId::$chapterId';
    for (final entry in _entries) {
      if (entry.uid == uid) return entry;
    }
    return null;
  }

  bool contains(String sourceKey, String detailId, String chapterId) =>
      find(sourceKey, detailId, chapterId) != null;

  List<ChapterCacheEntry> byWork(String sourceKey, String detailId) {
    final workUid = '$sourceKey::$detailId';
    final list = _entries.where((e) => e.workUid == workUid).toList();
    list.sort((a, b) => a.chapterIndex.compareTo(b.chapterIndex));
    return list;
  }

  Future<Directory> _chaptersDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/chapter_cache');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  String _hashFor(String sourceKey, String detailId, String chapterId) =>
      md5.convert(utf8.encode('$sourceKey::$detailId::$chapterId')).toString();

  Future<Directory> directoryFor(ChapterCacheEntry entry) async {
    final base = await _chaptersDir();
    return Directory(
      '${base.path}/${_hashFor(entry.sourceKey, entry.detailId, entry.chapterId)}',
    );
  }

  String? _coverUrl(String? cover) {
    final u = (cover ?? '').trim();
    if (u.startsWith('http://') || u.startsWith('https://')) return u;
    return null;
  }

  Future<Uint8List> _defaultFetcher(
    String url,
    ComicImageConfig? config,
  ) async {
    return ComicImageProvider(
      url: url,
      headers: config?.headers ?? const {},
      scrambleBlocks: config?.scrambleBlocks ?? 0,
    ).fetchBytes();
  }

  Future<String?> _cacheCover(
    Directory dir,
    String? cover,
    ImageBytesFetcher fetcher,
    bool Function()? isCancelled,
  ) async {
    final url = _coverUrl(cover);
    if (url == null) return null;
    try {
      if (isCancelled?.call() == true) return null;
      final bytes = await fetcher(url, null);
      final name = 'cover.${_extensionFor(bytes)}';
      await File('${dir.path}/$name').writeAsBytes(bytes);
      return name;
    } catch (e) {
      debugPrint('离线缓存封面失败: $e');
      return null;
    }
  }

  Future<int> _directorySize(Directory dir) async {
    var total = 0;
    if (!await dir.exists()) return 0;
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        try {
          total += await entity.length();
        } catch (_) {}
      }
    }
    return total;
  }

  String _extensionFor(Uint8List bytes) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'jpg';
    }
    if (bytes.length >= 6 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46) {
      return 'gif';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'webp';
    }
    return 'img';
  }

  String _pageFileName(int index, Uint8List bytes) =>
      'page_${index.toString().padLeft(4, '0')}.${_extensionFor(bytes)}';

  /// 缓存当前话。取消或失败时会清理临时文件并保留原有缓存。
  ///
  /// 返回 null 表示下载被取消。
  Future<ChapterCacheEntry?> saveChapter({
    required String sourceKey,
    required String detailId,
    required String chapterId,
    required String workTitle,
    required String chapterTitle,
    required String kind,
    required double chapterIndex,
    required ChapterContent content,
    String? chapterGroup,
    String? author,
    String? cover,
    void Function(int done, int total)? onProgress,
    bool Function()? isCancelled,
    ImageBytesFetcher? imageFetcher,
  }) async {
    if (content is ComicContent && content.pages.isEmpty) {
      throw Exception('这一话没有图片');
    }
    if (content is! ComicContent && content is! NovelContent) {
      throw Exception('暂不支持这个章节类型');
    }

    final fetcher = imageFetcher ?? _defaultFetcher;
    final base = await _chaptersDir();
    final dirName = _hashFor(sourceKey, detailId, chapterId);
    final finalDir = Directory('${base.path}/$dirName');
    final partDir = Directory(
      '${base.path}/$dirName.part.${DateTime.now().microsecondsSinceEpoch}',
    );
    await partDir.create(recursive: true);

    void checkCancelled() {
      if (isCancelled?.call() == true) throw const _DownloadCancelled();
    }

    try {
      var pageFiles = <String>[];
      var imageFiles = <String, String>{};
      String? blocksFile;
      var byteSize = 0;

      if (content is ComicContent) {
        final hasCover = _coverUrl(cover) != null;
        final total = content.pages.length + (hasCover ? 1 : 0);
        var done = 0;
        onProgress?.call(done, total);
        for (var i = 0; i < content.pages.length; i++) {
          checkCancelled();
          final config = i < content.imageConfigs.length
              ? content.imageConfigs[i]
              : null;
          final fetchUrl = (config?.url?.isNotEmpty ?? false)
              ? config!.url!
              : content.pages[i];
          final bytes = await fetcher(fetchUrl, config);
          checkCancelled();
          final name = _pageFileName(i, bytes);
          await File('${partDir.path}/$name').writeAsBytes(bytes);
          pageFiles.add(name);
          done++;
          onProgress?.call(done, total);
        }
        if (hasCover) {
          checkCancelled();
          await _cacheCover(partDir, cover, fetcher, isCancelled);
          done++;
          onProgress?.call(done, total);
        }
      } else {
        final novel = content as NovelContent;
        final imageUrls = <String>[];
        final seen = <String>{};
        for (final block in novel.blocks) {
          if (block.type == 'img' && (block.url?.isNotEmpty ?? false)) {
            final u = block.url!;
            if (u.startsWith('http://') || u.startsWith('https://')) {
              if (seen.add(u)) imageUrls.add(u);
            }
          }
        }
        final hasCover = _coverUrl(cover) != null;
        final total = 1 + imageUrls.length + (hasCover ? 1 : 0);
        var done = 0;
        onProgress?.call(done, total);

        final rawBlocks = [for (final b in novel.blocks) b.toJson()];
        blocksFile = 'blocks.json';
        await File(
          '${partDir.path}/$blocksFile',
        ).writeAsString(jsonEncode(rawBlocks));
        done++;
        onProgress?.call(done, total);

        for (final url in imageUrls) {
          checkCancelled();
          try {
            final bytes = await fetcher(url, null);
            checkCancelled();
            final name = 'img_${done}.${_extensionFor(bytes)}';
            await File('${partDir.path}/$name').writeAsBytes(bytes);
            imageFiles[url] = name;
          } catch (e) {
            debugPrint('离线缓存小说插图失败: $e');
          }
          done++;
          onProgress?.call(done, total);
        }
        if (hasCover) {
          checkCancelled();
          await _cacheCover(partDir, cover, fetcher, isCancelled);
          done++;
          onProgress?.call(done, total);
        }
      }

      checkCancelled();
      if (await finalDir.exists()) await finalDir.delete(recursive: true);
      await partDir.rename(finalDir.path);
      byteSize = await _directorySize(finalDir);
      final coverFile = await _findCoverFile(finalDir);

      final entry = ChapterCacheEntry(
        sourceKey: sourceKey,
        detailId: detailId,
        chapterId: chapterId,
        workTitle: workTitle,
        chapterTitle: chapterTitle,
        kind: kind,
        chapterIndex: chapterIndex,
        downloadedAt: DateTime.now(),
        chapterGroup: chapterGroup,
        author: author,
        cover: cover,
        coverFile: coverFile,
        pageFiles: pageFiles,
        imageFiles: imageFiles,
        blocksFile: blocksFile,
        byteSize: byteSize,
      );
      _entries.removeWhere((e) => e.uid == entry.uid);
      _entries.insert(0, entry);
      notifyListeners();
      await _persist();
      return entry;
    } on _DownloadCancelled {
      try {
        if (await partDir.exists()) await partDir.delete(recursive: true);
      } catch (_) {}
      return null;
    } catch (e) {
      try {
        if (await partDir.exists()) await partDir.delete(recursive: true);
      } catch (_) {}
      rethrow;
    }
  }

  Future<String?> _findCoverFile(Directory dir) async {
    if (!await dir.exists()) return null;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File) {
        final name = entity.uri.pathSegments.isEmpty
            ? ''
            : entity.uri.pathSegments.last;
        if (name.startsWith('cover.')) return name;
      }
    }
    return null;
  }

  Future<void> _persist() async {
    await _store.writeList([for (final e in _entries) e.toJson()]);
  }

  Future<ChapterContent?> loadContent(ChapterCacheEntry entry) async {
    final dir = await directoryFor(entry);
    if (!await dir.exists()) return null;
    if (entry.isComic) {
      final pages = <String>[];
      for (final name in entry.pageFiles) {
        final path = '${dir.path}/$name';
        if (!await File(path).exists()) return null;
        pages.add(path);
      }
      if (pages.isEmpty) return null;
      return ComicContent(pages, title: entry.chapterTitle);
    }

    final blocksName = entry.blocksFile ?? 'blocks.json';
    final file = File('${dir.path}/$blocksName');
    if (!await file.exists()) return null;
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! List) return null;
    final blocks = <Block>[];
    for (final raw in decoded) {
      if (raw is! Map) continue;
      final b = Block.fromJson(Map<String, dynamic>.from(raw));
      if (b.type == 'img') {
        final localName = entry.imageFiles[b.url ?? ''];
        if (localName != null) {
          final localPath = '${dir.path}/$localName';
          if (await File(localPath).exists()) {
            blocks.add(Block.image(localPath));
            continue;
          }
        }
      }
      blocks.add(b);
    }
    return NovelContent(blocks, title: entry.chapterTitle);
  }

  Future<String?> coverPath(ChapterCacheEntry entry) async {
    final name = entry.coverFile;
    if (name == null || name.isEmpty) return null;
    final dir = await directoryFor(entry);
    final path = '${dir.path}/$name';
    return await File(path).exists() ? path : null;
  }

  Future<void> remove(ChapterCacheEntry entry) async {
    final dir = await directoryFor(entry);
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (e) {
      debugPrint('删除离线缓存失败: $e');
    }
    _entries.removeWhere((e) => e.uid == entry.uid);
    notifyListeners();
    await _persist();
  }
}
