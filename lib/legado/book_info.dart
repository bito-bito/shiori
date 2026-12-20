/// 简化版 BookInfo（替代原项目里依赖 json_annotation 的实体）。
class BookInfo {
  String id;
  String name;
  String author;
  String coverUrl;
  String category;
  String description;
  String latestChapter;
  String sourceUrl;
  String bookUrl;
  String originName;
  String tocUrl;

  BookInfo({
    this.id = '',
    this.name = '',
    this.author = '',
    this.coverUrl = '',
    this.category = '',
    this.description = '',
    this.latestChapter = '',
    this.sourceUrl = '',
    this.bookUrl = '',
    this.originName = '',
    this.tocUrl = '',
  });
}
