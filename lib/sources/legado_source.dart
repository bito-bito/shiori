import '../core/models.dart';
import '../core/source.dart';
import '../legado/engine/book_source_engine.dart';
import '../legado/model/book_source.dart';
import '../legado/model/search_book.dart';
import '../legado/store.dart';

/// 把导入的 Legado（阅读 3.0）书源包装成栞的 [Source]。
class LegadoSource extends Source {
  LegadoSource(this.record);

  final LegadoRecord record;
  final BookSourceEngine _engine = BookSourceEngine();

  /// 最近一次搜索的结果缓存：loadDetail 时作为 seed，补全规则里缺失的
  /// 书名/作者/封面（很多书源 ruleBookInfo 只写了简介和封面）。
  final Map<String, SearchBook> _seeds = <String, SearchBook>{};

  BookSource get _bs => record.source;

  @override
  String get key => record.id;

  @override
  String get name =>
      _bs.bookSourceName.isEmpty ? _bs.bookSourceUrl : _bs.bookSourceName;

  @override
  MediaType get type => MediaType.novel;

  @override
  String get language => '中文';

  @override
  Future<List<SearchItem>> search(String keyword, {int page = 1}) async {
    final kw = keyword.trim();
    if (kw.isEmpty) return const [];
    if (_bs.searchUrl.trim().isEmpty) {
      throw SourceException('这个书源没有 searchUrl，不能用于搜索');
    }
    final list = await _engine.search(_bs, kw, page);
    for (final b in list) {
      _seeds[b.bookUrl] = b;
    }
    return [
      for (final b in list)
        SearchItem(
          sourceKey: key,
          id: b.bookUrl,
          title: _cleanTitle(b.name),
          cover: _abs(b.coverUrl),
          author: b.author.isEmpty ? null : b.author,
          description: b.intro.isEmpty ? null : b.intro,
          tags: _splitTags(b.kind),
        )
    ];
  }

  @override
  Future<WorkDetail> loadDetail(String id) async {
    final seed = _seeds[id];
    final info = await _engine.bookInfo(_bs, id, seed: seed);
    final tocUrl = info.tocUrl.isEmpty ? id : info.tocUrl;
    final chapters = await _engine.toc(_bs, tocUrl);
    final list = <ChapterInfo>[];
    String? group;
    for (final c in chapters) {
      if (c.isVolume) {
        group = c.name;
        continue;
      }
      list.add(ChapterInfo(
        id: c.url,
        title: c.name,
        index: list.length.toDouble(),
        group: group,
      ));
    }
    final seedName = seed?.name.trim() ?? '';
    final title = seedName.isNotEmpty ? _cleanTitle(seedName) : _cleanTitle(info.name);
    return WorkDetail(
      sourceKey: key,
      id: id,
      title: title.isEmpty ? id : title,
      cover: _abs(info.coverUrl),
      author: info.author.isEmpty ? null : info.author,
      description: info.description.isEmpty ? null : info.description,
      tags: _splitTags(info.category),
      chapters: list,
    );
  }

  @override
  Future<ChapterContent> loadChapter(String detailId, String chapterId) async {
    final text = await _engine.content(_bs, chapterId);
    final blocks = <Block>[];
    for (final line in text.split(RegExp(r'\r?\n'))) {
      final t = line.trim();
      if (t.isEmpty) continue;
      blocks.add(Block.paragraph(t));
    }
    if (blocks.isEmpty) {
      throw SourceException('章节内容为空（可能是登录/付费章节，或该源规则需要不支持的 JS 能力）');
    }
    return NovelContent(blocks);
  }

  static String _cleanTitle(String s) =>
      s.replaceAll(RegExp(r'\s+'), ' ').trim();

  static List<String> _splitTags(String raw) {
    if (raw.trim().isEmpty) return const [];
    return raw
        .split(RegExp(r'[,，、|│/\\n]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .take(8)
        .toList();
  }

  static String? _abs(String raw) {
    final v = raw.trim();
    if (v.isEmpty) return null;
    if (v.startsWith('//')) return 'https:$v';
    return v;
  }
}
