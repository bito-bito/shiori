import 'package:flutter/material.dart';

import '../../store/chapter_cache_store.dart';
import '../widgets/book_cover.dart';
import 'reader_page.dart';

/// 本地离线缓存列表。断网时从这里直接打开已下载的章节。
class DownloadsPage extends StatelessWidget {
  const DownloadsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = ChapterCacheStore.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('本地下载')),
      body: SafeArea(
        top: false,
        child: AnimatedBuilder(
          animation: store,
          builder: (context, _) {
            final groups = _group(store.entries);
            if (groups.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.download_for_offline_outlined,
                        size: 44,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '还没有离线缓存',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '阅读时轻点页面中间显示控制栏，再点「下载」即可缓存整话。',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }

            return ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
              itemCount: groups.length,
              itemBuilder: (context, i) => _WorkGroupCard(group: groups[i]),
            );
          },
        ),
      ),
    );
  }

  static List<_WorkGroup> _group(List<ChapterCacheEntry> entries) {
    final map = <String, _WorkGroup>{};
    for (final e in entries) {
      final group = map.putIfAbsent(
        e.workUid,
        () => _WorkGroup(
          sourceKey: e.sourceKey,
          detailId: e.detailId,
          workTitle: e.workTitle,
          author: e.author,
          cover: e.cover,
        ),
      );
      group.entries.add(e);
    }
    final groups = map.values.toList();
    for (final group in groups) {
      group.entries.sort((a, b) => a.chapterIndex.compareTo(b.chapterIndex));
    }
    groups.sort((a, b) {
      final ad = a.entries
          .map((e) => e.downloadedAt)
          .reduce((x, y) => x.isAfter(y) ? x : y);
      final bd = b.entries
          .map((e) => e.downloadedAt)
          .reduce((x, y) => x.isAfter(y) ? x : y);
      return bd.compareTo(ad);
    });
    return groups;
  }
}

class _WorkGroup {
  _WorkGroup({
    required this.sourceKey,
    required this.detailId,
    required this.workTitle,
    required this.author,
    required this.cover,
  });

  final String sourceKey;
  final String detailId;
  final String workTitle;
  final String? author;
  final String? cover;
  final List<ChapterCacheEntry> entries = [];
}

class _WorkGroupCard extends StatelessWidget {
  const _WorkGroupCard({required this.group});

  final _WorkGroup group;

  Future<String?> _coverPath() {
    final first = group.entries.isNotEmpty ? group.entries.first : null;
    if (first == null) return Future.value(null);
    return ChapterCacheStore.instance.coverPath(first);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final totalBytes = group.entries.fold<int>(0, (sum, e) => sum + e.byteSize);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: t.colorScheme.surfaceContainerHighest.withValues(alpha: .28),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 8, 4),
            child: Row(
              children: [
                FutureBuilder<String?>(
                  future: _coverPath(),
                  builder: (context, snap) => ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: SizedBox(
                      width: 42,
                      height: 58,
                      child: BookCover(
                        url: snap.data ?? group.cover,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.workTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: t.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        [
                          if ((group.author ?? '').trim().isNotEmpty)
                            group.author!,
                          '${group.entries.length} 话',
                          _sizeLabel(totalBytes),
                        ].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: t.textTheme.bodySmall?.copyWith(
                          color: t.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, indent: 12, endIndent: 12),
          for (final entry in group.entries)
            _ChapterTile(group: group, entry: entry),
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}

class _ChapterTile extends StatelessWidget {
  const _ChapterTile({required this.group, required this.entry});

  final _WorkGroup group;
  final ChapterCacheEntry entry;

  void _open(BuildContext context) {
    final chapters = group.entries.map((e) => e.chapterInfo).toList();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReaderPage(
          sourceKey: entry.sourceKey,
          detailId: entry.detailId,
          chapter: entry.chapterInfo,
          bookTitle: group.workTitle,
          bookAuthor: group.author,
          bookCover: group.cover,
          chapters: chapters,
        ),
      ),
    );
  }

  Future<void> _remove(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除离线缓存'),
        content: Text('删除「${entry.chapterTitle}」的本地缓存？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ChapterCacheStore.instance.remove(entry);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return ListTile(
      dense: true,
      visualDensity: VisualDensity.compact,
      contentPadding: const EdgeInsets.only(left: 16, right: 4),
      title: Text(
        entry.chapterTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        _sizeLabel(entry.byteSize),
        style: t.textTheme.bodySmall?.copyWith(
          color: t.colorScheme.onSurfaceVariant,
        ),
      ),
      trailing: IconButton(
        tooltip: '删除',
        icon: const Icon(Icons.delete_outline, size: 18),
        onPressed: () => _remove(context),
      ),
      onTap: () => _open(context),
    );
  }
}

String _sizeLabel(int bytes) {
  if (bytes <= 0) return '离线';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}
