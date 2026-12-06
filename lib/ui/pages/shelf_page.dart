import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../store/stores.dart';
import 'detail_page.dart';

class ShelfPage extends StatefulWidget {
  const ShelfPage({super.key});

  @override
  State<ShelfPage> createState() => _ShelfPageState();
}

class _ShelfPageState extends State<ShelfPage> {
  bool _onlyFavorite = false;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: AnimatedBuilder(
          animation: ShelfStore.instance,
          builder: (context, _) {
            final all = ShelfStore.instance.items;
            final items = _onlyFavorite ? all.where((e) => e.favorite).toList() : all;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                  child: Row(
                    children: [
                      Text('书架', style: t.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w700, letterSpacing: 2)),
                      const Spacer(),
                      if (all.isNotEmpty)
                        Text('${all.length} 部', style: t.textTheme.bodySmall?.copyWith(
                          color: t.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
                if (all.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                    child: Row(
                      children: [
                        _chip(t, '全部', !_onlyFavorite, () => setState(() => _onlyFavorite = false)),
                        const SizedBox(width: 8),
                        _chip(
                          t,
                          '收藏 ${all.where((e) => e.favorite).length}',
                          _onlyFavorite,
                          () => setState(() => _onlyFavorite = true),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: items.isEmpty ? _empty(t, all.isEmpty) : _grid(t, items),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _chip(ThemeData t, String label, bool selected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? t.colorScheme.primary.withValues(alpha: .22)
              : t.colorScheme.surfaceContainerHighest.withValues(alpha: .25),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(label, style: t.textTheme.labelMedium?.copyWith(
          color: selected ? t.colorScheme.primary : t.colorScheme.onSurfaceVariant)),
      ),
    );
  }

  Widget _empty(ThemeData t, bool shelfEmpty) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(shelfEmpty ? Icons.auto_stories_outlined : Icons.star_border,
              size: 54,
              color: t.colorScheme.onSurfaceVariant.withValues(alpha: .5)),
          const SizedBox(height: 12),
          Text(shelfEmpty ? '书架还空着' : '还没有收藏',
              style: t.textTheme.bodyMedium?.copyWith(
                color: t.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 4),
          Text(shelfEmpty ? '去「发现」搜一本，详情页点「加入书架」' : '详情页右上角可以标星',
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
          onLongPress: () => _showActions(context, it),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      it.cover == null
                          ? Container(color: t.colorScheme.surfaceContainerHighest)
                          : Image.network(it.cover!, fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                color: t.colorScheme.surfaceContainerHighest,
                                child: const Icon(Icons.broken_image_outlined, size: 18),
                              )),
                      if (it.favorite)
                        Positioned(
                          right: 5,
                          top: 5,
                          child: Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: .55),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Icon(Icons.star, size: 12, color: Color(0xFFE8C46A)),
                          ),
                        ),
                    ],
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

  Future<void> _showActions(BuildContext context, ShelfItem item) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(item.favorite ? Icons.star_border : Icons.star),
              title: Text(item.favorite ? '取消收藏' : '收藏'),
              onTap: () => Navigator.pop(ctx, 'fav'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('移出书架'),
              onTap: () => Navigator.pop(ctx, 'remove'),
            ),
          ],
        ),
      ),
    );
    if (action == 'fav') {
      await ShelfStore.instance.toggleFavorite(item.uid);
    } else if (action == 'remove') {
      await ShelfStore.instance.remove(item.uid);
    }
  }
}
