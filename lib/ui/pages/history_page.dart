import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../store/stores.dart';
import '../widgets/book_cover.dart';
import 'detail_page.dart';

class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: AnimatedBuilder(
          animation: HistoryStore.instance,
          builder: (context, _) {
            final items = HistoryStore.instance.items;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                  child: Row(
                    children: [
                      Text('历史', style: t.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w700, letterSpacing: 2)),
                      const Spacer(),
                      if (items.isNotEmpty)
                        TextButton(
                          onPressed: () => _confirmClear(context),
                          child: Text('清空',
                              style: t.textTheme.bodySmall?.copyWith(
                                color: t.colorScheme.onSurfaceVariant)),
                        ),
                    ],
                  ),
                ),
                Expanded(child: items.isEmpty ? _empty(t) : _list(t, items)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _empty(ThemeData t) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.history, size: 52,
              color: t.colorScheme.onSurfaceVariant.withValues(alpha: .45)),
          const SizedBox(height: 12),
          Text('还没有阅读记录', style: t.textTheme.bodyMedium?.copyWith(
            color: t.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }

  Widget _list(ThemeData t, List<HistoryItem> items) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final it = items[i];
        return Dismissible(
          key: ValueKey(it.uid),
          direction: DismissDirection.endToStart,
          background: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 18),
            decoration: BoxDecoration(
              color: t.colorScheme.errorContainer.withValues(alpha: .5),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.delete_outline),
          ),
          onDismissed: (_) => HistoryStore.instance.remove(it.uid),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => DetailPage(sourceKey: it.sourceKey, workId: it.id),
            )),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: t.colorScheme.surfaceContainerHighest.withValues(alpha: .22),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(7),
                    child: SizedBox(
                      width: 48,
                      height: 66,
                      child: it.cover == null
                          ? Container(color: t.colorScheme.surfaceContainerHighest)
                          : BookCover(
                              url: it.cover,
                              fit: BoxFit.cover,
                              errorBuilder: (_) => Container(
                                color: t.colorScheme.surfaceContainerHighest)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: t.textTheme.titleSmall),
                        const SizedBox(height: 4),
                        Text(it.chapterTitle ?? '未开始阅读',
                            maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: t.textTheme.bodySmall?.copyWith(
                              color: t.colorScheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(_relativeTime(it.readAt),
                      style: t.textTheme.labelSmall?.copyWith(
                        color: t.colorScheme.onSurfaceVariant.withValues(alpha: .7))),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  String _relativeTime(DateTime t) {
    final now = DateTime.now();
    final d = now.difference(t);
    if (d.inMinutes < 1) return '刚刚';
    if (d.inMinutes < 60) return '${d.inMinutes} 分钟前';
    if (d.inHours < 24 && now.day == t.day) {
      return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    }
    if (d.inDays < 2) return '昨天';
    if (d.inDays < 7) return '${d.inDays} 天前';
    return '${t.month}-${t.day}';
  }

  Future<void> _confirmClear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空历史'),
        content: const Text('会删除全部阅读记录，书架和进度不受影响。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('清空')),
        ],
      ),
    );
    if (ok == true) await HistoryStore.instance.clear();
  }
}
