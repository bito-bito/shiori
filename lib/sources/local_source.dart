import '../core/models.dart';
import '../core/source.dart';
import '../local/local_store.dart';

/// 本地书源：把导入的 TXT / EPUB 接到现有的详情页和阅读器链路上。
class LocalBookSource extends Source {
  @override
  String get key => 'local';

  @override
  String get name => '本地图书';

  @override
  MediaType get type => MediaType.novel;

  @override
  bool get searchable => false;

  @override
  Future<List<SearchItem>> search(String keyword, {int page = 1}) async {
    final books = LocalBookStore.instance.search(keyword);
    return [
      for (final b in books)
        SearchItem(
          sourceKey: key,
          id: b.id,
          title: b.title,
          cover: b.cover,
          author: b.author,
          tags: ['本地', b.fileType.toUpperCase()],
          description: b.description,
        ),
    ];
  }

  @override
  Future<WorkDetail> loadDetail(String id) async {
    final book = LocalBookStore.instance.byId(id);
    if (book == null) throw SourceException('本地书籍不存在');
    return WorkDetail(
      sourceKey: key,
      id: book.id,
      title: book.title,
      cover: book.cover,
      author: book.author,
      description: book.description ?? '本地导入 · ${book.fileType.toUpperCase()}',
      chapters: book.chapters,
      tags: ['本地', book.fileType.toUpperCase()],
    );
  }

  @override
  Future<ChapterContent> loadChapter(String detailId, String chapterId) async {
    final book = LocalBookStore.instance.byId(detailId);
    if (book == null) throw SourceException('本地书籍不存在');
    final blocks = await LocalBookStore.instance.loadChapterBlocks(
      detailId,
      chapterId,
    );
    String? title;
    for (final c in book.chapters) {
      if (c.id == chapterId) {
        title = c.title;
        break;
      }
    }
    return NovelContent(blocks, title: title);
  }
}
