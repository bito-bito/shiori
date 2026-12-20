import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as hp;
import 'package:http/http.dart' as http;

import '../core/models.dart';
import '../core/net_config.dart';
import '../core/source.dart';

/// 内置小说源：SF 轻小说（菠萝包）。
///
/// 参考 go-novel-dl 的 internal/site/sfacg.go 移植：
///   - 搜索：s.sfacg.com 的旧版综合搜索页
///   - 详情/目录：m.sfacg.com/b/{id}/ 与 /i/{id}/
///   - 正文：m.sfacg.com/c/{chapterId}/
///
/// 之所以先做 SF 而不是 linovelib：linovelib 的搜索现在被 Cloudflare +
/// 图片验证码挡住（POST /S6/ 返回「搜索验证」），而 SF 可从国内直连且免验证。
class SfacgSource extends Source {
  static const _base = 'https://m.sfacg.com';
  static const _searchBase = 'https://s.sfacg.com';
  static const _ua =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 '
      '(KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1';

  final http.Client _client = NetConfig.instance.createClient();

  @override
  String get key => 'sfacg';

  @override
  String get name => 'SF轻小说';

  @override
  MediaType get type => MediaType.novel;

  @override
  String get language => '中文';

  Future<String> _get(String url) async {
    final res = await _client.get(
      Uri.parse(url),
      headers: {
        'User-Agent': _ua,
        'Accept-Language': 'zh-CN,zh;q=0.9',
      },
    ).timeout(NetConfig.instance.timeout);
    if (res.statusCode >= 400) {
      throw SourceException('SF轻小说请求失败：HTTP ${res.statusCode}');
    }
    return utf8.decode(res.bodyBytes, allowMalformed: true);
  }

  // ---------------------------------------------------------------- 搜索

  @override
  Future<List<SearchItem>> search(String keyword, {int page = 1}) async {
    final k = keyword.trim();
    if (k.isEmpty) return [];
    final html = await _get(
        '$_searchBase/?Key=${Uri.encodeQueryComponent(k)}&S=1&SS=0');
    final doc = hp.parse(html);
    final out = <SearchItem>[];
    final seen = <String>{};

    for (final ul in doc.querySelectorAll('ul')) {
      final style = ul.attributes['style'] ?? '';
      if (!style.contains('width:100%')) continue;

      Element? link;
      String? id;
      for (final a in ul.querySelectorAll('a')) {
        final href = a.attributes['href'] ?? '';
        final m = RegExp(r'book\.sfacg\.com/Novel/(\d+)').firstMatch(href) ??
            RegExp(r'/Novel/(\d+)').firstMatch(href);
        if (m != null) {
          link = a;
          id = m.group(1);
          break;
        }
      }
      if (link == null || id == null || !seen.add(id)) continue;

      Element? infoLi;
      for (final c in ul.children) {
        if (c.localName == 'li' &&
            !c.classes.contains('Conjunction')) {
          infoLi = c;
          break;
        }
      }
      final lines = infoLi == null ? <String>[] : _linesWithBreaks(infoLi);
      final author = lines.length > 1 ? _parseSearchAuthor(lines[1]) : '';
      final desc = lines.length > 2 ? lines.sublist(2).join('\n') : '';

      Element? coverImg;
      for (final img in ul.querySelectorAll('img')) {
        if (img.parent?.classes.contains('Conjunction') == true) {
          coverImg = img;
          break;
        }
      }
      final cover = _abs(coverImg?.attributes['src'] ?? '');

      out.add(SearchItem(
        sourceKey: key,
        id: id,
        title: _clean(link.text),
        cover: cover.isEmpty ? null : cover,
        author: author.isEmpty ? null : author,
        description: desc.isEmpty ? null : desc,
      ));
    }
    return out;
  }

  static String _parseSearchAuthor(String value) {
    var v = value.trim();
    if (v.startsWith('综合信息：')) v = v.substring('综合信息：'.length).trim();
    final slash = v.indexOf('/');
    if (slash >= 0) v = v.substring(0, slash);
    return v.trim();
  }

  // ---------------------------------------------------------------- 详情

  @override
  Future<WorkDetail> loadDetail(String id) async {
    final infoHtml = await _get('$_base/b/$id/');
    final tocHtml = await _get('$_base/i/$id/');
    final infoDoc = hp.parse(infoHtml);
    final tocDoc = hp.parse(tocHtml);

    final title = _clean(infoDoc.querySelector('span.book_newtitle')?.text ?? '');
    final info3 = infoDoc.querySelector('span.book_info3')?.text ?? '';
    final author = info3.split('/').first.trim();
    final description = _clean(infoDoc.querySelector('li.book_bk_qs1')?.text ?? '');
    final cover = _abs(infoDoc.querySelector('ul.book_info img')?.attributes['src'] ?? '');

    final tags = <String>[];
    for (final span in infoDoc.querySelectorAll('div.book_info2 span')) {
      final t = _clean(span.text);
      if (t.isNotEmpty) tags.add(t);
    }

    final chapters = <ChapterInfo>[];
    for (final mulu in tocDoc.querySelectorAll('div.mulu')) {
      final volume = _clean(mulu.text);
      final box = _nextElementSibling(mulu);
      if (box == null) continue;
      for (final a in box.querySelectorAll('a')) {
        final href = a.attributes['href'] ?? '';
        final m = RegExp(r'/c/(\d+)').firstMatch(href);
        if (m == null) continue;
        final t = _clean(a.text);
        if (t.isEmpty) continue;
        chapters.add(ChapterInfo(
          id: m.group(1)!,
          title: t,
          index: chapters.length.toDouble(),
          group: volume.isEmpty ? null : volume,
        ));
      }
    }

    return WorkDetail(
      sourceKey: key,
      id: id,
      title: title,
      cover: cover.isEmpty ? null : cover,
      author: author.isEmpty ? null : author,
      description: description.isEmpty ? null : description,
      tags: tags,
      chapters: chapters,
    );
  }

  // ---------------------------------------------------------------- 正文

  @override
  Future<ChapterContent> loadChapter(String detailId, String chapterId) async {
    final html = await _get('$_base/c/$chapterId/');
    if (html.contains('本章为VIP章节')) {
      throw SourceException('这一章是 VIP 章节，暂不支持阅读');
    }
    final doc = hp.parse(html);
    final title = _chapterTitle(doc);
    final container = doc.querySelector('div.yuedu.Content_Frame');
    if (container == null) {
      throw SourceException('未找到章节正文（可能被站点改版或需要登录）');
    }
    final blocks = _collectBlocks(container);
    if (blocks.isEmpty) {
      throw SourceException('章节正文为空');
    }
    return NovelContent(blocks, title: title);
  }

  static String _chapterTitle(Document doc) {
    final items = doc.querySelectorAll('ul.book_view_top li');
    for (final li in items) {
      final t = _clean(li.text);
      if (t.isNotEmpty && t != '返回' && t != '目录') return t;
    }
    return '';
  }

  /// 把正文容器递归拆成段落/图片块，按文档顺序。
  /// 对应 go-novel-dl 的 parseSfacgChapterParagraphs + collectSfacgTextLines。
  static List<Block> _collectBlocks(Element container) {
    final blocks = <Block>[];
    final buf = StringBuffer();

    void flush() {
      final t = _clean(buf.toString());
      buf.clear();
      if (t.isEmpty || _isNav(t)) return;
      blocks.add(Block.paragraph(t));
    }

    void walk(Node node) {
      if (node is Text) {
        buf.write(node.data);
        return;
      }
      if (node is! Element) return;
      final name = node.localName;
      if (node.classes.contains('yuedu_menu') ||
          node.classes.contains('Tips') ||
          name == 'script' ||
          name == 'style') {
        return;
      }
      if (name == 'img') {
        final src = _abs(node.attributes['src'] ?? '');
        final pending = _clean(buf.toString());
        buf.clear();
        if (pending.isNotEmpty && !_isNav(pending)) {
          blocks.add(Block.paragraph(pending));
        }
        if (src.isNotEmpty) blocks.add(Block.image(src));
        return;
      }
      if (name == 'br') {
        flush();
        return;
      }
      final isBlock = name == 'p' ||
          name == 'div' ||
          name == 'li' ||
          name == 'h1' ||
          name == 'h2' ||
          name == 'h3';
      if (isBlock) flush();
      for (final c in node.nodes) {
        walk(c);
      }
      if (isBlock) flush();
    }

    for (final c in container.nodes) {
      walk(c);
    }
    flush();
    return blocks;
  }

  static bool _isNav(String t) =>
      t == '上一章' || t == '目录' || t == '下一章';

  // ---------------------------------------------------------------- 工具

  static Element? _nextElementSibling(Element e) {
    final parent = e.parent;
    if (parent == null) return null;
    final nodes = parent.nodes;
    final i = nodes.indexOf(e);
    if (i < 0) return null;
    for (var j = i + 1; j < nodes.length; j++) {
      final n = nodes[j];
      if (n is Element) return n;
    }
    return null;
  }

  static String _textWithBreaks(Node node) {
    if (node is Text) return node.data;
    if (node is Element) {
      if (node.localName == 'br') return '\n';
      return node.nodes.map(_textWithBreaks).join();
    }
    return '';
  }

  static List<String> _linesWithBreaks(Element el) => _textWithBreaks(el)
      .split('\n')
      .map(_clean)
      .where((s) => s.isNotEmpty)
      .toList();

  /// 与 go-novel-dl 的 cleanText 等价：去 NBSP，按行压缩空白并丢空行。
  static String _clean(String value) {
    final v = value.replaceAll('\u00a0', ' ').replaceAll('\r', '');
    final lines = <String>[];
    for (final raw in v.split('\n')) {
      final line = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (line.isNotEmpty) lines.add(line);
    }
    return lines.join('\n');
  }

  static String _abs(String raw) {
    final v = raw.trim();
    if (v.isEmpty) return '';
    if (v.startsWith('//')) return 'https:$v';
    if (v.startsWith('http://') || v.startsWith('https://')) return v;
    return v.startsWith('/') ? '$_base$v' : '$_base/$v';
  }
}
