import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models.dart';
import '../../kira/models/novel_reader_settings.dart';
import '../../sources/registry.dart';
import '../../store/stores.dart';
import '../widgets/book_cover.dart';
import 'reader_page.dart';
import 'reader_settings_page.dart';
import 'source_search_page.dart';

class DetailPage extends StatefulWidget {
  const DetailPage({super.key, required this.sourceKey, required this.workId});

  final String sourceKey;
  final String workId;

  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  WorkDetail? _detail;
  String? _error;
  bool _loading = true;
  bool _descExpanded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    final source = Sources.byKey(widget.sourceKey);
    if (source == null) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '源不存在：${widget.sourceKey}';
      });
      return;
    }
    try {
      final d = await source.loadDetail(widget.workId);
      if (!mounted) return;
      setState(() {
        _detail = d;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  ChapterInfo? _currentChapter(WorkDetail d) {
    final uid = '${d.sourceKey}::${d.id}';
    String? lastId;
    for (final h in HistoryStore.instance.items) {
      if (h.uid == uid) {
        lastId = h.chapterId;
        break;
      }
    }
    if (lastId != null) {
      for (final c in d.chapters) {
        if (c.id == lastId) return c;
      }
    }
    return null;
  }

  Future<void> _openChapter(WorkDetail d, ChapterInfo c) async {
    final uid = '${d.sourceKey}::${d.id}';
    await HistoryStore.instance.record(HistoryItem(
      sourceKey: d.sourceKey,
      id: d.id,
      title: d.title,
      cover: d.cover,
      chapterId: c.id,
      chapterTitle: c.title,
    ));
    if (ShelfStore.instance.contains(uid)) {
      await ShelfStore.instance.setLastChapter(uid, c.title);
    }
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ReaderPage(
        sourceKey: d.sourceKey,
        detailId: d.id,
        chapter: c,
        bookTitle: d.title,
        bookAuthor: d.author,
        bookCover: d.cover,
        chapters: d.chapters,
      ),
    ));
    if (mounted) setState(() {});
  }

  void _startReading(WorkDetail d) {
    if (d.chapters.isEmpty) return;
    _openChapter(d, _currentChapter(d) ?? d.chapters.first);
  }

  void _share(WorkDetail d) {
    final name = Sources.byKey(d.sourceKey)?.name ?? d.sourceKey;
    final text =
        '${d.title}${d.author == null || d.author!.isEmpty ? '' : ' - ${d.author}'}（$name）';
    Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('已复制到剪贴板'),
        duration: Duration(seconds: 1),
      ),
    );
  }

  Future<void> _openReaderSettings(WorkDetail d) async {
    final src = Sources.byKey(d.sourceKey);
    if (src?.type == MediaType.novel) {
      NovelReaderSettings s;
      try {
        s = await NovelReaderSettings.load();
      } catch (_) {
        s = const NovelReaderSettings();
      }
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => NovelReaderSettingsPage(initial: s),
      ));
    } else {
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => const ComicReaderSettingsPage(),
      ));
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    if (_loading) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    if (_error != null || _detail == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              _error ?? '加载失败',
              textAlign: TextAlign.center,
              style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.error),
            ),
          ),
        ),
      );
    }

    final d = _detail!;
    final source = Sources.byKey(d.sourceKey);
    final isNovel = source?.type == MediaType.novel;
    final item = ShelfItem(
      sourceKey: d.sourceKey,
      id: d.id,
      title: d.title,
      cover: d.cover,
      author: d.author,
    );

    return AnimatedBuilder(
      animation: ShelfStore.instance,
      builder: (context, _) {
        final inShelf = ShelfStore.instance.contains(item.uid);
        final inFav = inShelf &&
            ShelfStore.instance.items
                .firstWhere((e) => e.uid == item.uid, orElse: () => item)
                .favorite;
        final current = _currentChapter(d);

        return Scaffold(
          body: CustomScrollView(
            slivers: [
              SliverAppBar(
                pinned: true,
                expandedHeight: 230,
                backgroundColor: t.scaffoldBackgroundColor,
                surfaceTintColor: Colors.transparent,
                flexibleSpace: FlexibleSpaceBar(
                  background: _Backdrop(cover: d.cover),
                ),
              ),
              SliverToBoxAdapter(
                child: _infoSection(
                    t, d, item, inShelf, inFav, isNovel, current),
              ),
              SliverToBoxAdapter(child: _description(t, d)),
              if (d.tagGroups.isNotEmpty)
                SliverToBoxAdapter(child: _tagInfoSection(t, d)),
              SliverToBoxAdapter(child: _readerRow(t, isNovel)),
              SliverToBoxAdapter(child: _catalogHeader(t, d, isNovel)),
              _chapterSliver(t, d, current),
              const SliverToBoxAdapter(child: SizedBox(height: 32)),
            ],
          ),
        );
      },
    );
  }

  Widget _infoSection(
    ThemeData t,
    WorkDetail d,
    ShelfItem item,
    bool inShelf,
    bool inFav,
    bool isNovel,
    ChapterInfo? current,
  ) {
    final source = Sources.byKey(d.sourceKey);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _cover(t, d.cover, 108, 152),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.title,
                      style: t.textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w700, height: 1.2),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      d.author == null || d.author!.isEmpty ? '未知作者' : d.author!,
                      style: t.textTheme.bodySmall
                          ?.copyWith(color: t.colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _chip(t, source?.name ?? d.sourceKey, filled: true),
                        if (d.tagGroups.isEmpty)
                          for (final tag in d.tags.take(6)) _chip(t, tag),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              FilledButton.icon(
                onPressed: d.chapters.isEmpty ? null : () => _startReading(d),
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('开始阅读'),
                style: FilledButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  current == null
                      ? (isNovel ? '从第一章开始' : '从第一话开始')
                      : '继续 ${current.title}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t.textTheme.bodySmall
                      ?.copyWith(color: t.colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _ActionButton(
                  icon: inShelf ? Icons.bookmark : Icons.bookmark_border,
                  label: inShelf ? '已在书架' : '加入书架',
                  onTap: () => ShelfStore.instance.toggle(item),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ActionButton(
                  icon: inFav ? Icons.favorite : Icons.favorite_border,
                  label: inFav ? '已收藏' : '收藏',
                  color: inFav ? const Color(0xFFE8C46A) : null,
                  onTap: () async {
                    if (!inShelf) {
                      await ShelfStore.instance.add(item);
                    }
                    await ShelfStore.instance.toggleFavorite(item.uid);
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ActionButton(
                  icon: Icons.share_outlined,
                  label: '分享',
                  onTap: () => _share(d),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ActionButton(
                  icon: Icons.refresh,
                  label: '刷新',
                  onTap: _load,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  Widget _cover(ThemeData t, String? cover, double w, double h) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: w,
        height: h,
        color: t.colorScheme.surfaceContainerHighest,
        child: cover == null
            ? Icon(Icons.menu_book_outlined,
                color: t.colorScheme.onSurfaceVariant)
            : BookCover(
                url: cover,
                fit: BoxFit.cover,
                errorBuilder: (_) => Icon(Icons.broken_image_outlined,
                    color: t.colorScheme.onSurfaceVariant),
              ),
      ),
    );
  }

  Widget _chip(ThemeData t, String text, {bool filled = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: filled
            ? t.colorScheme.primary.withValues(alpha: .22)
            : t.colorScheme.surfaceContainerHighest.withValues(alpha: .35),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: t.textTheme.labelSmall?.copyWith(
          color: filled
              ? t.colorScheme.primary
              : t.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _description(ThemeData t, WorkDetail d) {
    final desc = (d.description ?? '').trim();
    if (desc.isEmpty) return const SizedBox.shrink();
    final long = desc.length > 140;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('描述', style: t.textTheme.titleSmall),
          const SizedBox(height: 6),
          Text(
            desc,
            maxLines: _descExpanded || !long ? null : 5,
            overflow: _descExpanded || !long ? null : TextOverflow.ellipsis,
            style: t.textTheme.bodySmall?.copyWith(
              color: t.colorScheme.onSurfaceVariant,
              height: 1.6,
            ),
          ),
          if (long)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _descExpanded = !_descExpanded),
                child: Text(_descExpanded ? '收起' : '展开全部'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tagInfoSection(ThemeData t, WorkDetail d) {
    final source = Sources.byKey(d.sourceKey);
    final canSearch = source?.searchable == true;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('信息', style: t.textTheme.titleSmall),
              const Spacer(),
              if (canSearch)
                TextButton.icon(
                  onPressed: () =>
                      _openSourceSearch(d.title, scope: SearchScope.title),
                  icon: const Icon(Icons.search, size: 18),
                  label: const Text('在该站搜索'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 34),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < d.tagGroups.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _tagGroupRow(t, d.tagGroups[i], i, canSearch),
            ),
        ],
      ),
    );
  }

  Widget _tagGroupRow(
    ThemeData t,
    TagGroup group,
    int index,
    bool canSearch,
  ) {
    final color = _tagGroupColors[index % _tagGroupColors.length];
    final searchable = canSearch && _isSearchableTagGroup(group.key);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            _localizeTagGroup(group.key),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final value in group.values)
                _tagValueChip(
                  t,
                  value,
                  searchable
                      ? () => _openSourceSearch(
                            value,
                            scope: _tagSearchScope(group.key) ?? SearchScope.all,
                          )
                      : null,
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _tagValueChip(ThemeData t, String value, VoidCallback? onTap) {
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: t.colorScheme.surfaceContainerHighest.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: t.colorScheme.outlineVariant.withValues(alpha: .28),
        ),
      ),
      child: Text(value, style: t.textTheme.bodySmall),
    );
    if (onTap == null) return child;
    return Tooltip(
      message: '在该站搜索「$value」',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: child,
      ),
    );
  }

  void _openSourceSearch(String keyword, {SearchScope? scope}) {
    final d = _detail;
    if (d == null) return;
    final source = Sources.byKey(d.sourceKey);
    if (source == null || !source.searchable) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SourceSearchPage(
          sourceKey: d.sourceKey,
          initialKeyword: keyword,
          initialScope: scope,
        ),
      ),
    );
  }

  SearchScope? _tagSearchScope(String key) {
    switch (key.toLowerCase()) {
      case 'author':
      case 'authors':
        return SearchScope.author;
      case 'tag':
      case 'tags':
        return SearchScope.tag;
      case 'actor':
      case 'actors':
      case 'character':
      case 'characters':
        return SearchScope.actor;
      case 'work':
      case 'works':
        return SearchScope.title;
      default:
        return null;
    }
  }

  Widget _readerRow(ThemeData t, bool isNovel) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Column(
        children: [
          Divider(
              height: 1,
              color: t.colorScheme.outlineVariant.withValues(alpha: .35)),
          InkWell(
            onTap: () => _openReaderSettings(_detail!),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Text('阅读器',
                      style: t.textTheme.bodySmall
                          ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                  const SizedBox(width: 18),
                  Text(isNovel ? '小说排版' : '经典阅读器',
                      style: t.textTheme.bodyMedium),
                  const SizedBox(width: 4),
                  const Icon(Icons.expand_more, size: 18),
                  const Spacer(),
                  Text('全局默认',
                      style: t.textTheme.bodySmall
                          ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
          ),
          Divider(
              height: 1,
              color: t.colorScheme.outlineVariant.withValues(alpha: .35)),
        ],
      ),
    );
  }

  Widget _catalogHeader(ThemeData t, WorkDetail d, bool isNovel) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
      child: Row(
        children: [
          Text('目录', style: t.textTheme.titleSmall),
          const SizedBox(width: 8),
          Text(
            '共 ${d.chapters.length} ${isNovel ? '章' : '话'}',
            style: t.textTheme.bodySmall
                ?.copyWith(color: t.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _chapterSliver(ThemeData t, WorkDetail d, ChapterInfo? current) {
    final entries = <Object>[];
    String? lastGroup;
    for (final c in d.chapters) {
      final g = c.group;
      if (g != null && g.isNotEmpty && g != lastGroup) {
        entries.add(g);
        lastGroup = g;
      }
      entries.add(c);
    }

    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, i) {
          final e = entries[i];
          if (e is String) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Row(
                children: [
                  Container(
                    width: 3,
                    height: 14,
                    decoration: BoxDecoration(
                      color: t.colorScheme.primary,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      e,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.textTheme.labelLarge
                          ?.copyWith(color: t.colorScheme.primary),
                    ),
                  ),
                ],
              ),
            );
          }
          final c = e as ChapterInfo;
          final isCurrent = current?.id == c.id;
          return ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            leading: Icon(
              isCurrent ? Icons.play_circle_fill : Icons.article_outlined,
              size: 18,
              color: isCurrent
                  ? t.colorScheme.primary
                  : t.colorScheme.onSurfaceVariant,
            ),
            title: Text(
              c.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: isCurrent
                  ? t.textTheme.bodyMedium?.copyWith(
                      color: t.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    )
                  : null,
            ),
            trailing: Icon(Icons.chevron_right,
                size: 18, color: t.colorScheme.onSurfaceVariant),
            onTap: () => _openChapter(d, c),
          );
        },
        childCount: entries.length,
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        decoration: BoxDecoration(
          color: t.colorScheme.surfaceContainerHighest.withValues(alpha: .22),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: t.colorScheme.outlineVariant.withValues(alpha: .25),
          ),
        ),
        child: Column(
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(height: 5),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.textTheme.labelSmall
                  ?.copyWith(color: t.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _Backdrop extends StatelessWidget {
  const _Backdrop({this.cover});

  final String? cover;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (cover != null)
          ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 26, sigmaY: 26),
            child: BookCover(
              url: cover,
              fit: BoxFit.cover,
              errorBuilder: (_) =>
                  Container(color: t.colorScheme.surfaceContainerHighest),
            ),
          )
        else
          Container(color: t.colorScheme.surfaceContainerHighest),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withValues(alpha: .30),
                Colors.transparent,
                t.scaffoldBackgroundColor,
              ],
              stops: const [0, .55, 1],
            ),
          ),
        ),
      ],
    );
  }
}

String _localizeTagGroup(String key) {
  switch (key.toLowerCase()) {
    case 'author':
    case 'authors':
      return '作者';
    case 'tag':
    case 'tags':
      return '标签';
    case 'work':
    case 'works':
      return '作品';
    case 'actor':
    case 'actors':
    case 'character':
    case 'characters':
      return '角色';
    case 'view':
    case 'views':
      return '浏览量';
    case 'update':
    case 'updatetime':
      return '更新时间';
    case 'like':
    case 'likes':
    case 'likescount':
      return '喜欢';
    case 'series':
      return '系列';
    default:
      return key;
  }
}

bool _isSearchableTagGroup(String key) {
  final k = key.toLowerCase();
  return !const {
    'view',
    'views',
    'update',
    'updatetime',
    'like',
    'likes',
    'likescount',
  }.contains(k);
}

const List<Color> _tagGroupColors = [
  Color(0xFF2563EB),
  Color(0xFF0D9488),
  Color(0xFFDC2626),
  Color(0xFFDB2777),
  Color(0xFF7C3AED),
  Color(0xFF4F46E5),
];
