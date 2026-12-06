import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../sources/registry.dart';
import '../../store/stores.dart';
import 'reader_page.dart';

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

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final source = Sources.byKey(widget.sourceKey);
    if (source == null) {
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

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final d = _detail;
    return Scaffold(
      appBar: AppBar(
        title: Text(d?.title ?? '加载中', maxLines: 1, overflow: TextOverflow.ellipsis),
        backgroundColor: Colors.transparent,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : _error != null
              ? Center(child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(_error!, textAlign: TextAlign.center,
                      style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.error)),
                ))
              : _buildContent(t, d!),
    );
  }

  Widget _buildContent(ThemeData t, WorkDetail d) {
    final shelf = ShelfStore.instance;
    final item = ShelfItem(
      sourceKey: d.sourceKey,
      id: d.id,
      title: d.title,
      cover: d.cover,
      author: d.author,
    );
    return AnimatedBuilder(
      animation: shelf,
      builder: (context, _) {
        final inShelf = shelf.contains(item.uid);
        final inFav = shelf.items
            .firstWhere((e) => e.uid == item.uid, orElse: () => item)
            .favorite;
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          itemCount: d.chapters.length + 2,
          itemBuilder: (context, i) {
            if (i == 0) return _header(t, d, inShelf, inFav, item);
            if (i == 1) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
                child: Row(
                  children: [
                    Text('目录', style: t.textTheme.titleSmall),
                    const SizedBox(width: 8),
                    Text('共 ${d.chapters.length} 话',
                        style: t.textTheme.bodySmall?.copyWith(
                          color: t.colorScheme.onSurfaceVariant)),
                  ],
                ),
              );
            }
            final c = d.chapters[i - 2];
            return ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              title: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: c.group == null ? null : Text(c.group!,
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: const Icon(Icons.chevron_right, size: 18),
              onTap: () {
                // 记历史；已在书架的顺便更新「读到第几话」
                HistoryStore.instance.record(HistoryItem(
                  sourceKey: d.sourceKey,
                  id: d.id,
                  title: d.title,
                  cover: d.cover,
                  chapterId: c.id,
                  chapterTitle: c.title,
                ));
                if (ShelfStore.instance.contains(item.uid)) {
                  ShelfStore.instance.setLastChapter(item.uid, c.title);
                }
                Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => ReaderPage(
                    sourceKey: d.sourceKey,
                    detailId: d.id,
                    chapter: c,
                  ),
                ));
              },
            );
          },
        );
      },
    );
  }

  Widget _header(ThemeData t, WorkDetail d, bool inShelf, bool inFav, ShelfItem item) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 104,
                height: 148,
                child: d.cover == null
                    ? Container(color: t.colorScheme.surfaceContainerHighest)
                    : Image.network(d.cover!, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            Container(color: t.colorScheme.surfaceContainerHighest)),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(d.title, style: t.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final tag in d.tags.take(6))
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: t.colorScheme.primary.withValues(alpha: .14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(tag, style: t.textTheme.labelSmall?.copyWith(
                            color: t.colorScheme.primary)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: () => ShelfStore.instance.toggle(item),
                        icon: Icon(inShelf ? Icons.check : Icons.add, size: 18),
                        label: Text(inShelf ? '已在书架' : '加入书架'),
                      ),
                      const SizedBox(width: 6),
                      if (inShelf)
                        IconButton(
                          tooltip: inFav ? '取消收藏' : '收藏',
                          onPressed: () => ShelfStore.instance.toggleFavorite(item.uid),
                          icon: Icon(
                            inFav ? Icons.star : Icons.star_border,
                            color: inFav ? const Color(0xFFE8C46A) : null,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        if (d.description != null && d.description!.trim().isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(d.description!, style: t.textTheme.bodySmall?.copyWith(
            color: t.colorScheme.onSurfaceVariant, height: 1.5)),
        ],
      ],
    );
  }
}
