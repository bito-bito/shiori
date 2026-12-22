/// 全局数据模型：漫画与轻小说共用一套结构，只有「一话的内容」不同。
library;

enum MediaType { comic, novel }

/// 搜索字段范围。Venera 源接口没有统一的字段参数，目前禁漫源用
/// `main_tag` 映射（0 综合 / 1 作品 / 2 作者 / 3 标签 / 4 角色）。
/// [all] 是 App 层的“全字段”：依次查下面五个范围并合并去重。
enum SearchScope {
  all('全字段', 0),
  site('综合', 0),
  work('作品', 1),
  author('作者', 2),
  tag('标签', 3),
  actor('角色', 4);

  const SearchScope(this.label, this.jmMainTag);

  final String label;

  /// 禁漫 `/search` 的 `main_tag` 参数；0 表示不附加参数。
  final int jmMainTag;

  /// 全字段搜索时依次查询的范围。
  static const List<SearchScope> fieldScopes = [
    SearchScope.site,
    SearchScope.work,
    SearchScope.author,
    SearchScope.tag,
    SearchScope.actor,
  ];

  static SearchScope fromName(String? value) {
    // 0.15.0 的旧名称：title 实际对应综合搜索。
    if (value == 'title') return SearchScope.site;
    for (final scope in values) {
      if (scope.name == value) return scope;
    }
    return SearchScope.all;
  }
}

/// 搜索结果条目（列表页用，字段尽量少）。
class SearchItem {
  const SearchItem({
    required this.sourceKey,
    required this.id,
    required this.title,
    this.cover,
    this.author,
    this.tags = const [],
    this.description,
  });

  final String sourceKey;
  final String id;
  final String title;
  final String? cover;
  final String? author;
  final List<String> tags;
  final String? description;
}

/// 搜索结果里的一个分页。
class SearchPageResult {
  const SearchPageResult({required this.items, this.maxPage});

  final List<SearchItem> items;

  /// 源给出的总页数；没有提供时为 null，由调用方继续翻页直到空页。
  final int? maxPage;
}

/// 合并多次搜索的结果：按 sourceKey + id 去重，取最大的 maxPage。
///
/// 用于禁漫“全字段”搜索，把综合/作品/作者/标签/角色五次查询拼成一个结果页。
SearchPageResult mergeSearchResults(Iterable<SearchPageResult> results) {
  final seen = <String>{};
  final items = <SearchItem>[];
  int? maxPage;
  for (final result in results) {
    for (final item in result.items) {
      if (seen.add('${item.sourceKey}\u0000${item.id}')) items.add(item);
    }
    final pages = result.maxPage;
    if (pages != null && (maxPage == null || pages > maxPage)) {
      maxPage = pages;
    }
  }
  return SearchPageResult(items: items, maxPage: maxPage);
}

/// 源声明的一个搜索选项组（例如禁漫的「排序」）。
class SourceSearchOption {
  const SourceSearchOption({
    required this.label,
    required this.values,
    required this.defaultValue,
    this.type = 'select',
  });

  final String label;
  final List<SourceSearchOptionValue> values;
  final String defaultValue;
  final String type;
}

class SourceSearchOptionValue {
  const SourceSearchOptionValue(this.value, this.label);

  final String value;
  final String label;
}

/// 详情页里一组带类别的站点标签，例如 Author / Tag / Work / Actor。
class TagGroup {
  const TagGroup({required this.key, required this.values});

  final String key;
  final List<String> values;
}

/// 章节。index 用于排序和"第几话"识别。
class ChapterInfo {
  const ChapterInfo({
    required this.id,
    required this.title,
    required this.index,
    this.group,
  });

  final String id;
  final String title;
  final double index;
  final String? group;
}

/// 作品详情。
class WorkDetail {
  const WorkDetail({
    required this.sourceKey,
    required this.id,
    required this.title,
    required this.chapters,
    this.cover,
    this.author,
    this.description,
    this.tags = const [],
    this.tagGroups = const [],
  });

  final String sourceKey;
  final String id;
  final String title;
  final List<ChapterInfo> chapters;
  final String? cover;
  final String? author;
  final String? description;
  final List<String> tags;

  /// 站点返回的分类标签（作者/标签/作品/角色等），用于详情页「信息」区域。
  final List<TagGroup> tagGroups;
}

/// 一话的内容。
sealed class ChapterContent {
  const ChapterContent();
}

/// 单张漫画图片的加载配置：源可以要求带请求头、换 URL 或还原乱序分块。
class ComicImageConfig {
  const ComicImageConfig({
    this.url,
    this.headers = const {},
    this.scrambleBlocks = 0,
  });

  /// 可选：覆盖后的图片请求地址。
  final String? url;

  /// 源要求的图片请求头。
  final Map<String, String> headers;

  /// 把图片纵向切成 N 块后倒序排列（禁漫等源使用）；0/1 表示不做处理。
  final int scrambleBlocks;

  bool get hasOverrides =>
      (url != null && url!.isNotEmpty) ||
      headers.isNotEmpty ||
      scrambleBlocks > 1;
}

class ComicContent extends ChapterContent {
  const ComicContent(this.pages, {this.title, this.imageConfigs = const []});
  final List<String> pages;
  final String? title;

  /// 与 [pages] 一一对应的图片配置，支持源返回的请求头与图片还原规则。
  final List<ComicImageConfig> imageConfigs;
}

class NovelContent extends ChapterContent {
  const NovelContent(this.blocks, {this.title});
  final List<Block> blocks;
  final String? title;
}

/// 小说正文的结构化块。不给源下发 HTML 的权利，避免样式污染。
class Block {
  const Block.paragraph(this.text) : type = 'p', url = null;
  const Block.image(this.url) : type = 'img', text = null;
  const Block.heading(this.text) : type = 'h', url = null;

  final String type;
  final String? text;
  final String? url;

  Map<String, dynamic> toJson() => {'type': type, 'text': text, 'url': url};

  factory Block.fromJson(Map<String, dynamic> json) {
    final type = json['type'] as String? ?? 'p';
    final text = json['text'] as String?;
    switch (type) {
      case 'img':
        return Block.image(json['url'] as String? ?? '');
      case 'h':
        return Block.heading(text ?? '');
      default:
        return Block.paragraph(text ?? '');
    }
  }
}

/// 书架条目：记录用户收藏的作品，与源解耦（源没了书架还在）。
class ShelfItem {
  ShelfItem({
    required this.sourceKey,
    required this.id,
    required this.title,
    this.cover,
    this.author,
    this.addedAt,
    this.lastChapter,
    this.favorite = false,
  });

  final String sourceKey;
  final String id;
  final String title;
  final String? cover;
  final String? author;
  final DateTime? addedAt;
  final String? lastChapter;
  final bool favorite;

  String get uid => '$sourceKey::$id';

  Map<String, dynamic> toJson() => {
        'sourceKey': sourceKey,
        'id': id,
        'title': title,
        'cover': cover,
        'author': author,
        'addedAt': (addedAt ?? DateTime.now()).toIso8601String(),
        'lastChapter': lastChapter,
        'favorite': favorite,
      };

  factory ShelfItem.fromJson(Map<String, dynamic> j) => ShelfItem(
        sourceKey: j['sourceKey'] as String,
        id: j['id'] as String,
        title: j['title'] as String,
        cover: j['cover'] as String?,
        author: j['author'] as String?,
        addedAt: DateTime.tryParse(j['addedAt'] as String? ?? ''),
        lastChapter: j['lastChapter'] as String?,
        favorite: j['favorite'] as bool? ?? false,
      );
}

/// 阅读记录。按「作品」聚合，同一作品只留最近一条。
class HistoryItem {
  HistoryItem({
    required this.sourceKey,
    required this.id,
    required this.title,
    this.cover,
    this.chapterId,
    this.chapterTitle,
    DateTime? readAt,
  }) : readAt = readAt ?? DateTime.now();

  final String sourceKey;
  final String id;
  final String title;
  final String? cover;
  final String? chapterId;
  final String? chapterTitle;
  final DateTime readAt;

  String get uid => '$sourceKey::$id';

  Map<String, dynamic> toJson() => {
        'sourceKey': sourceKey,
        'id': id,
        'title': title,
        'cover': cover,
        'chapterId': chapterId,
        'chapterTitle': chapterTitle,
        'readAt': readAt.toIso8601String(),
      };

  factory HistoryItem.fromJson(Map<String, dynamic> j) => HistoryItem(
        sourceKey: j['sourceKey'] as String,
        id: j['id'] as String,
        title: j['title'] as String,
        cover: j['cover'] as String?,
        chapterId: j['chapterId'] as String?,
        chapterTitle: j['chapterTitle'] as String?,
        readAt: DateTime.tryParse(j['readAt'] as String? ?? '') ?? DateTime.now(),
      );
}
