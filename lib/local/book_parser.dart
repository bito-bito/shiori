import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:fast_gbk/fast_gbk.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:xml/xml.dart' as xml;

import '../core/models.dart';

/// 解析出来的章节（内存结构，导入时转换成持久化 JSON）。
class ParsedChapter {
  ParsedChapter({required this.title, required this.blocks});

  final String title;
  final List<Block> blocks;
}

/// 解析出来的一整本书。
class ParsedBook {
  ParsedBook({
    required this.title,
    required this.chapters,
    required this.fileType,
    this.author,
    this.description,
    this.coverPath,
  });

  final String title;
  final String? author;
  final String? description;
  final String? coverPath;
  final List<ParsedChapter> chapters;
  final String fileType;
}

/// TXT / EPUB 解析。纯 Dart，不依赖 Flutter UI。
class LocalBookParser {
  LocalBookParser._();

  static const Set<String> _imageExts = {'jpg', 'jpeg', 'png', 'gif', 'webp'};

  // ------------------------------------------------------------- TXT

  static ParsedBook parseTxt(String fileName, Uint8List bytes) {
    final title = _fileNameTitle(fileName);
    final text = _decodeText(bytes).replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    if (text.trim().isEmpty) {
      throw const FormatException('TXT 文件是空的');
    }
    final lines = text.split('\n');
    final author = _findAuthor(lines);

    final headingRe = RegExp(
      r'^\s*第\s*[0-9零〇一二三四五六七八九十百千万两]+\s*[章回节卷部篇集话](?=\s|$|[：:、.])',
    );
    final specialRe = RegExp(
      r'^\s*(?:序章|楔子|引子|前言|序言|尾声|终章|后记|番外篇?|(?:Chapter|CHAPTER)\s+\d+)(?=\s|$|[：:、.])',
    );
    final looseHeadingRe = RegExp(
      r'^\s*第\s*[0-9零〇一二三四五六七八九十百千万两]+\s*[章卷]\s*\S.{0,18}$',
    );
    bool isHeading(String line) {
      final t = line.trim();
      if (t.isEmpty || t.length > 60) return false;
      if (headingRe.hasMatch(t) || specialRe.hasMatch(t)) return true;
      // 「第一章起航」这类没有空格的写法；只对章/卷放宽，避免把正文里的
      // 「第一回合…」「第一节课…」误判成标题。
      return t.length <= 24 &&
          !RegExp(r'[。！？!?…]$').hasMatch(t) &&
          looseHeadingRe.hasMatch(t);
    }

    final headingIdx = <int>[];
    for (var i = 0; i < lines.length; i++) {
      if (isHeading(lines[i])) headingIdx.add(i);
    }

    // 没有章节标题：按段落拆成若干部分，避免整本书塞进一个超长章节。
    if (headingIdx.isEmpty) {
      final blocks = _linesToBlocks(lines);
      if (blocks.isEmpty) throw const FormatException('TXT 文件是空的');
      final parts = _chunkBlocks(blocks);
      final chapters = <ParsedChapter>[];
      for (var i = 0; i < parts.length; i++) {
        chapters.add(ParsedChapter(
          title: parts.length == 1 ? '全文' : '第 ${i + 1} 部分',
          blocks: parts[i],
        ));
      }
      return ParsedBook(
        title: title,
        author: author,
        chapters: chapters,
        fileType: 'txt',
      );
    }

    final chapters = <ParsedChapter>[];
    var currentTitle = '';
    var buffer = <String>[];

    void flush() {
      if (buffer.isEmpty) return;
      final blocks = _linesToBlocks(buffer);
      buffer = <String>[];
      if (blocks.isEmpty) return;
      final t = currentTitle.trim();
      if (t.isEmpty) {
        // 第一个章节标题之前的文字：太短的一般是书名/作者，忽略。
        final chars = blocks.fold<int>(0, (n, b) => n + (b.text?.length ?? 0));
        if (blocks.length >= 3 || chars >= 80) {
          chapters.add(ParsedChapter(title: '前言', blocks: blocks));
        }
      } else {
        chapters.add(ParsedChapter(title: t, blocks: blocks));
      }
    }

    for (final line in lines) {
      if (isHeading(line)) {
        flush();
        currentTitle = _cleanText(line);
      } else {
        buffer.add(line);
      }
    }
    flush();

    if (chapters.isEmpty) {
      final blocks = _linesToBlocks(lines);
      if (blocks.isEmpty) throw const FormatException('TXT 文件是空的');
      return ParsedBook(
        title: title,
        author: author,
        chapters: [ParsedChapter(title: '全文', blocks: blocks)],
        fileType: 'txt',
      );
    }
    return ParsedBook(
      title: title,
      author: author,
      chapters: chapters,
      fileType: 'txt',
    );
  }

  // ------------------------------------------------------------ EPUB

  static ParsedBook parseEpub(
    String fileName,
    Uint8List bytes, {
    required String assetDir,
  }) {
    Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw const FormatException('不是有效的 EPUB 文件');
    }

    final files = <String, ArchiveFile>{};
    for (final f in archive.files) {
      if (!f.isFile) continue;
      final n = _normalizePath(f.name);
      if (n.isEmpty) continue;
      files.putIfAbsent(n, () => f);
      try {
        files.putIfAbsent(Uri.decodeFull(n), () => f);
      } catch (_) {}
    }

    String? opfPath;
    final containerFile = _findFile(files, 'META-INF/container.xml');
    if (containerFile != null) {
      try {
        final cdoc = xml.XmlDocument.parse(
          _decodeText(containerFile.readBytes() ?? Uint8List(0)),
        );
        for (final e in cdoc.descendants.whereType<xml.XmlElement>()) {
          if (e.name.local != 'rootfile') continue;
          final fp = e.getAttribute('full-path');
          if (fp != null && fp.isNotEmpty) {
            opfPath = _normalizePath(fp);
            break;
          }
        }
      } catch (_) {}
    }
    if (opfPath == null) {
      for (final k in files.keys) {
        if (k.toLowerCase().endsWith('.opf')) {
          opfPath = k;
          break;
        }
      }
    }
    final opf = opfPath;
    if (opf == null) throw const FormatException('EPUB 缺少 OPF 描述文件');

    final opfFile = _findFile(files, opf);
    if (opfFile == null) throw const FormatException('EPUB 缺少 OPF 描述文件');
    xml.XmlDocument opfDoc;
    try {
      opfDoc = xml.XmlDocument.parse(
        _decodeText(opfFile.readBytes() ?? Uint8List(0)),
      );
    } catch (_) {
      throw const FormatException('EPUB 的 OPF 文件无法解析');
    }

    String? firstLocalText(String local) {
      for (final e in opfDoc.descendants.whereType<xml.XmlElement>()) {
        if (e.name.local != local) continue;
        final t = _cleanText(e.innerText);
        if (t.isNotEmpty) return t;
      }
      return null;
    }

    final rawTitle = firstLocalText('title');
    final rawAuthor = firstLocalText('creator');
    final rawDesc = firstLocalText('description');
    final bookTitle = (rawTitle == null || rawTitle.isEmpty)
        ? _fileNameTitle(fileName)
        : rawTitle;
    final author = (rawAuthor == null || rawAuthor.isEmpty) ? null : rawAuthor;
    final description = _stripHtml(rawDesc);

    final manifest = <String, _ManifestItem>{};
    for (final e in opfDoc.descendants.whereType<xml.XmlElement>()) {
      if (e.name.local != 'item') continue;
      final id = e.getAttribute('id');
      if (id == null || id.isEmpty) continue;
      manifest[id] = _ManifestItem(
        href: e.getAttribute('href') ?? '',
        mediaType: (e.getAttribute('media-type') ?? '').toLowerCase(),
        properties: (e.getAttribute('properties') ?? '').toLowerCase(),
      );
    }

    final spineIds = <String>[];
    for (final e in opfDoc.descendants.whereType<xml.XmlElement>()) {
      if (e.name.local != 'itemref') continue;
      if ((e.getAttribute('linear') ?? '').toLowerCase() == 'no') continue;
      final id = e.getAttribute('idref');
      if (id != null && id.isNotEmpty) spineIds.add(id);
    }

    final opfDir = _dirName(opf);

    // NCX 目录 → 文件路径 → 章节标题
    final toc = <String, String>{};
    _ManifestItem? ncxItem;
    for (final item in manifest.values) {
      if (item.mediaType.contains('dtbncx') || item.href.toLowerCase().endsWith('.ncx')) {
        ncxItem = item;
        break;
      }
    }
    if (ncxItem != null) {
      final ncxPath = _joinPath(opfDir, ncxItem.href);
      final ncxFile = _findFile(files, ncxPath);
      if (ncxFile != null) {
        try {
          final nd = xml.XmlDocument.parse(
            _decodeText(ncxFile.readBytes() ?? Uint8List(0)),
          );
          for (final np in nd.descendants.whereType<xml.XmlElement>()) {
            if (np.name.local != 'navPoint') continue;
            String? label;
            String? src;
            for (final child in np.children.whereType<xml.XmlElement>()) {
              if (child.name.local == 'navLabel') {
                label = _cleanText(child.innerText);
              }
              if (child.name.local == 'content') {
                src = child.getAttribute('src');
              }
            }
            if (label == null || label.isEmpty || src == null || src.isEmpty) {
              continue;
            }
            final cleanSrc = src.split('#').first.split('?').first;
            final full = _joinPath(_dirName(ncxPath), cleanSrc);
            final key = _normalizePath(full);
            toc.putIfAbsent(key, () => label!);
            try {
              toc.putIfAbsent(_normalizePath(Uri.decodeFull(full)), () => label!);
            } catch (_) {}
          }
        } catch (_) {}
      }
    }

    Directory(assetDir).createSync(recursive: true);
    final saver = _EpubImageSaver(files, assetDir);

    // 封面：manifest 的 cover-image / metadata 的 cover / guide 的 cover
    String? coverPath;
    _ManifestItem? coverItem;
    String? coverGuideHref;
    for (final e in opfDoc.descendants.whereType<xml.XmlElement>()) {
      if (e.name.local == 'meta' &&
          (e.getAttribute('name') ?? '').toLowerCase() == 'cover') {
        final content = e.getAttribute('content');
        if (content != null && content.isNotEmpty) {
          coverItem = manifest[content];
        }
      }
      if (e.name.local == 'reference' &&
          (e.getAttribute('type') ?? '').toLowerCase() == 'cover') {
        coverGuideHref ??= e.getAttribute('href');
      }
    }
    if (coverItem == null) {
      for (final item in manifest.values) {
        if (item.properties.contains('cover-image')) {
          coverItem = item;
          break;
        }
      }
    }
    if (coverItem != null && coverItem.href.isNotEmpty) {
      coverPath = saver.saveCoverFromPath(
        _joinPath(opfDir, coverItem.href),
      );
    }
    if (coverPath == null &&
        coverGuideHref != null &&
        coverGuideHref.isNotEmpty) {
      final guidePath = _joinPath(opfDir, coverGuideHref);
      final guideFile = _findFile(files, guidePath);
      if (guideFile != null) {
        if (_imageExtension(guidePath) != null) {
          coverPath = saver.saveCoverFromPath(guidePath);
        } else {
          try {
            final hd = html_parser.parse(
              _decodeText(guideFile.readBytes() ?? Uint8List(0)),
            );
            final img = hd.querySelector('img')?.attributes['src'];
            if (img != null && img.isNotEmpty) {
              coverPath = saver.saveCover(img, guidePath);
            }
          } catch (_) {}
        }
      }
    }

    final chapters = <ParsedChapter>[];
    for (final idref in spineIds) {
      final item = manifest[idref];
      if (item == null) continue;
      if (item.properties.split(RegExp(r'\s+')).contains('nav')) continue;
      final href = item.href;
      final media = item.mediaType;
      final lowerHref = href.toLowerCase();
      if (!(media.contains('html') ||
          lowerHref.endsWith('.xhtml') ||
          lowerHref.endsWith('.html') ||
          lowerHref.endsWith('.htm'))) {
        continue;
      }
      final path = _joinPath(opfDir, href);
      final file = _findFile(files, path);
      if (file == null) continue;
      final data = file.readBytes();
      if (data == null) continue;

      dom.Document htmlDoc;
      try {
        htmlDoc = html_parser.parse(_decodeText(data));
      } catch (_) {
        continue;
      }
      final body = htmlDoc.body;
      if (body == null) continue;
      final blocks = _extractBlocks(body, path, saver);
      if (blocks.isEmpty) continue;

      String? tocTitle = toc[_normalizePath(path)];
      if (tocTitle == null) {
        try {
          tocTitle = toc[_normalizePath(Uri.decodeFull(path))];
        } catch (_) {}
      }
      String? heading;
      for (final b in blocks) {
        if (b.type == 'h' && (b.text ?? '').trim().isNotEmpty) {
          heading = b.text!.trim();
          break;
        }
      }
      var chapterTitle = _cleanText(
        tocTitle ?? heading ?? htmlDoc.querySelector('title')?.text ?? '',
      );
      if (chapterTitle.isEmpty) chapterTitle = '第 ${chapters.length + 1} 章';

      final onlyImages = blocks.every((b) => b.type == 'img');
      final lowerTitle = chapterTitle.toLowerCase();
      if (onlyImages &&
          (lowerTitle == 'cover' ||
              chapterTitle.contains('封面') ||
              chapterTitle.contains('书名页'))) {
        continue;
      }
      chapters.add(ParsedChapter(title: chapterTitle, blocks: blocks));
    }

    if (chapters.isEmpty) {
      throw const FormatException(
        'EPUB 中没有可读取的章节（可能被 DRM 加密，或格式不受支持）',
      );
    }
    return ParsedBook(
      title: bookTitle,
      author: author,
      description: description,
      coverPath: coverPath,
      chapters: chapters,
      fileType: 'epub',
    );
  }

  // -------------------------------------------------------- 公共工具

  static List<Block> _linesToBlocks(Iterable<String> lines) {
    final out = <Block>[];
    for (final raw in lines) {
      final t = raw.trim();
      if (t.isEmpty) continue;
      out.add(Block.paragraph(t));
    }
    return out;
  }

  static List<List<Block>> _chunkBlocks(List<Block> blocks) {
    const target = 3200;
    final out = <List<Block>>[];
    var current = <Block>[];
    var size = 0;
    for (final b in blocks) {
      final len = (b.text ?? '').length;
      if (current.isNotEmpty && size + len > target) {
        out.add(current);
        current = <Block>[];
        size = 0;
      }
      current.add(b);
      size += len;
    }
    if (current.isNotEmpty) out.add(current);
    return out;
  }

  static String? _findAuthor(List<String> lines) {
    final re = RegExp(
      r'^\s*(?:作\s*者|著\s*者|Author)\s*[:：]\s*(.+?)\s*$',
      caseSensitive: false,
    );
    for (final line in lines.take(40)) {
      final l = line.trim();
      if (l.length > 60) continue;
      final m = re.firstMatch(l);
      if (m == null) continue;
      final author = m
          .group(1)!
          .trim()
          .replaceAll(RegExp(r'\s*[著编]\s*$'), '')
          .trim();
      if (author.isNotEmpty && author.length <= 30) return author;
    }
    return null;
  }

  static String _fileNameTitle(String fileName) {
    final base = fileName.replaceAll('\\', '/').split('/').last;
    final dot = base.lastIndexOf('.');
    final s = (dot > 0 ? base.substring(0, dot) : base).trim();
    return s.isEmpty ? '未命名书籍' : s;
  }

  static String _cleanText(String s) => s
      .replaceAll('\u00a0', ' ')
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .replaceAll(RegExp(r'\s*\n\s*'), ' ')
      .trim();

  static String? _stripHtml(String? s) {
    if (s == null) return null;
    final t = _cleanText(
      s.replaceAll(RegExp(r'<[^>]*>'), ' ').replaceAll('&nbsp;', ' '),
    );
    return t.isEmpty ? null : t;
  }

  static String _decodeText(List<int> bytes) {
    if (bytes.length >= 2) {
      if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
        return _utf16(bytes.sublist(2), littleEndian: true);
      }
      if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
        return _utf16(bytes.sublist(2), littleEndian: false);
      }
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      return utf8.decode(bytes.sublist(3), allowMalformed: true);
    }
    try {
      return utf8.decode(bytes, allowMalformed: false);
    } catch (_) {}
    try {
      return gbk.decode(bytes);
    } catch (_) {}
    return utf8.decode(bytes, allowMalformed: true);
  }

  static String _utf16(List<int> bytes, {required bool littleEndian}) {
    final units = <int>[];
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      units.add(littleEndian
          ? bytes[i] | (bytes[i + 1] << 8)
          : (bytes[i] << 8) | bytes[i + 1]);
    }
    return String.fromCharCodes(units);
  }

  static List<Block> _extractBlocks(
    dom.Element root,
    String currentPath,
    _EpubImageSaver saver,
  ) {
    final out = <Block>[];
    final buffer = StringBuffer();

    void flush() {
      final text = buffer
          .toString()
          .replaceAll('\u00a0', ' ')
          .replaceAll(RegExp(r'[ \t\r\n]+'), ' ')
          .trim();
      buffer.clear();
      if (text.isNotEmpty) out.add(Block.paragraph(text));
    }

    const skipTags = {
      'script',
      'style',
      'head',
      'title',
      'meta',
      'link',
      'svg',
    };
    const blockTags = {
      'p',
      'div',
      'section',
      'article',
      'blockquote',
      'li',
      'ul',
      'ol',
      'table',
      'tr',
      'td',
      'th',
      'pre',
      'figure',
      'figcaption',
      'dl',
      'dt',
      'dd',
    };

    void walk(dom.Node node) {
      if (node is dom.Text) {
        buffer.write(node.text);
        return;
      }
      if (node is! dom.Element) return;
      final e = node;
      final tag = e.localName ?? '';
      if (skipTags.contains(tag)) return;
      if (tag == 'br') {
        flush();
        return;
      }
      if (tag == 'img') {
        flush();
        final src = e.attributes['src'] ?? '';
        final saved = saver.resolve(src, currentPath);
        if (saved != null) out.add(Block.image(saved));
        return;
      }
      if (RegExp(r'^h[1-6]$').hasMatch(tag)) {
        flush();
        final text = e.text
            .replaceAll('\u00a0', ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        if (text.isNotEmpty) out.add(Block.heading(text));
        return;
      }
      if (blockTags.contains(tag)) {
        flush();
        for (final c in e.nodes) {
          walk(c);
        }
        flush();
        return;
      }
      for (final c in e.nodes) {
        walk(c);
      }
    }

    for (final c in root.nodes) {
      walk(c);
    }
    flush();
    return out;
  }

  static String _normalizePath(String p) {
    final parts = p.replaceAll('\\', '/').split('/');
    final out = <String>[];
    for (final seg in parts) {
      if (seg.isEmpty || seg == '.') continue;
      if (seg == '..') {
        if (out.isNotEmpty) out.removeLast();
      } else {
        out.add(seg);
      }
    }
    return out.join('/');
  }

  static String _dirName(String path) {
    final i = path.lastIndexOf('/');
    return i >= 0 ? path.substring(0, i) : '';
  }

  static String _joinPath(String dir, String rel) {
    final clean = rel.replaceAll('\\', '/');
    if (clean.startsWith('/')) return _normalizePath(clean);
    return _normalizePath(dir.isEmpty ? clean : '$dir/$clean');
  }

  static ArchiveFile? _findFile(
    Map<String, ArchiveFile> files,
    String path,
  ) {
    final n = _normalizePath(path);
    final candidates = <String>[n];
    try {
      candidates.add(Uri.decodeFull(n));
    } catch (_) {}
    for (final c in candidates) {
      final f = files[c];
      if (f != null) return f;
    }
    final lower = n.toLowerCase();
    for (final entry in files.entries) {
      if (entry.key.toLowerCase() == lower) return entry.value;
    }
    return null;
  }

  static String? _imageExtension(String path) {
    final clean = path.split('#').first.split('?').first;
    final i = clean.lastIndexOf('.');
    if (i < 0) return null;
    var ext = clean.substring(i + 1).toLowerCase();
    if (ext == 'jpeg') ext = 'jpg';
    return _imageExts.contains(ext) ? ext : null;
  }
}

class _ManifestItem {
  _ManifestItem({
    required this.href,
    required this.mediaType,
    required this.properties,
  });

  final String href;
  final String mediaType;
  final String properties;
}

class _ImageData {
  _ImageData.remote(this.remoteUrl)
      : bytes = null,
        ext = null;
  _ImageData.bytes(this.bytes, this.ext) : remoteUrl = null;

  final String? remoteUrl;
  final Uint8List? bytes;
  final String? ext;
}

class _EpubImageSaver {
  _EpubImageSaver(this.files, this.assetDir);

  final Map<String, ArchiveFile> files;
  final String assetDir;
  int _seq = 0;

  String? resolve(String src, String currentPath) {
    final data = _read(src, currentPath);
    if (data == null) return null;
    if (data.remoteUrl != null) return data.remoteUrl;
    final bytes = data.bytes;
    final ext = data.ext;
    if (bytes == null || ext == null) return null;
    _seq++;
    final out = File(
      '$assetDir/img_${_seq.toString().padLeft(3, '0')}.$ext',
    );
    out.writeAsBytesSync(bytes, flush: true);
    return out.path;
  }

  String? saveCover(String src, String currentPath) {
    final data = _read(src, currentPath);
    if (data == null) return null;
    final bytes = data.bytes;
    final ext = data.ext;
    if (bytes == null || ext == null) return null;
    final out = File('$assetDir/cover.$ext');
    out.writeAsBytesSync(bytes, flush: true);
    return out.path;
  }

  String? saveCoverFromPath(String path) {
    final file = LocalBookParser._findFile(files, path);
    if (file == null) return null;
    final ext = LocalBookParser._imageExtension(file.name) ??
        LocalBookParser._imageExtension(path);
    if (ext == null) return null;
    final bytes = file.readBytes();
    if (bytes == null) return null;
    final out = File('$assetDir/cover.$ext');
    out.writeAsBytesSync(bytes, flush: true);
    return out.path;
  }

  _ImageData? _read(String rawSrc, String currentPath) {
    var src = rawSrc.trim();
    if (src.isEmpty) return null;
    if (src.startsWith('//')) src = 'https:$src';
    if (src.startsWith('http://') || src.startsWith('https://')) {
      return _ImageData.remote(src);
    }
    if (src.startsWith('data:')) {
      final m = RegExp(
        r'^data:image/([a-zA-Z0-9.+-]+);base64,(.*)$',
        dotAll: true,
      ).firstMatch(src);
      if (m == null) return null;
      var ext = m.group(1)!.toLowerCase();
      if (ext == 'jpeg') ext = 'jpg';
      if (!LocalBookParser._imageExts.contains(ext)) return null;
      try {
        final b64 = m.group(2)!.replaceAll(RegExp(r'\s+'), '');
        return _ImageData.bytes(base64Decode(b64), ext);
      } catch (_) {
        return null;
      }
    }
    final clean = src.split('#').first.split('?').first;
    final full = LocalBookParser._joinPath(
      LocalBookParser._dirName(currentPath),
      clean,
    );
    final file = LocalBookParser._findFile(files, full);
    if (file == null) return null;
    final ext = LocalBookParser._imageExtension(file.name) ??
        LocalBookParser._imageExtension(full);
    if (ext == null) return null;
    final bytes = file.readBytes();
    if (bytes == null) return null;
    return _ImageData.bytes(bytes, ext);
  }
}
