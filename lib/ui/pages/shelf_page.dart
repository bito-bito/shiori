import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../store/stores.dart';
import 'detail_page.dart';

class ShelfPage extends StatelessWidget {
  const ShelfPage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: AnimatedBuilder(
          animation: ShelfStore.instance,
          builder: (context, _) {
            final items = ShelfStore.instance.items;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                  child: Row(
                    children: [
                      Text('书架', style: t.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w700, letterSpacing: 2)),
                      const Spacer(),
                      if (items.isNotEmpty)
                        Text('${items.length} 部', style: t.textTheme.bodySmall?.copyWith(
                          color: t.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
                Expanded(
                  child: items.isEmpty ? _empty(t) : _grid(t, items),
                ),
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
          Icon(Icons.auto_stories_outlined, size: 54,
              color: t.colorScheme.onSurfaceVariant.withValues(alpha: .5)),
          const SizedBox(height: 12),
          Text('书架还空着', style: t.textTheme.bodyMedium?.copyWith(
            color: t.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 4),
          Text('去「发现」搜一本，详情页点「加入书架」',
              style: t.textTheme.bodySmall?.copyWith(
                color: t.colorScheme.onSurfaceVariant.withValues(alpha: .7))),
        ],
      ),
    );
  }

  Widget _grid(ThemeData t, List<ShelfItem> items) {
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 118,
        childAspectRatio: 0.56,
        crossAxisSpacing: 12,
        mainAxisSpacing: 14,
      ),
      itemCount: items.length,
      itemBuilder: (context, i) {
        final it = items[i];
        return GestureDetector(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => DetailPage(sourceKey: it.sourceKey, workId: it.id),
          )),
          onLongPress: () => _confirmRemove(context, it),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox.expand(
                    child: it.cover == null
                        ? Container(color: t.colorScheme.surfaceContainerHighest)
                        : Image.network(it.cover!, fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              color: t.colorScheme.surfaceContainerHighest,
                              child: const Icon(Icons.broken_image_outlined, size: 18),
                            )),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(it.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: t.textTheme.labelMedium),
            ],
          ),
        );
      },
    );
  }

  Future<void> _confirmRemove(BuildContext context, ShelfItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('移出书架'),
        content: Text('「${item.title}」将从书架移除，阅读进度不受影响。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('移除')),
        ],
      ),
    );
    if (ok == true) await ShelfStore.instance.remove(item.uid);
  }
}
