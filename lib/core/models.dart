/// 全局数据模型：漫画与轻小说共用一套结构，只有「一话的内容」不同。
library;

enum MediaType { comic, novel }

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
  });

  final String sourceKey;
  final String id;
  final String title;
  final List<ChapterInfo> chapters;
  final String? cover;
  final String? author;
  final String? description;
  final List<String> tags;
}

/// 一话的内容。
sealed class ChapterContent {
  const ChapterContent();
}

class ComicContent extends ChapterContent {
  const ComicContent(this.pages, {this.title});
  final List<String> pages;
  final String? title;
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
