import 'package:flutter/material.dart';

import '../../core/models.dart';
import 'book_cover.dart';

/// 搜索结果卡片：封面 + 标题 + 站点标签。
class SearchItemCard extends StatelessWidget {
  const SearchItemCard({super.key, required this.item, required this.onTap});

  final SearchItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final tags = item.tags
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .take(2)
        .join(' · ');

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: AspectRatio(
              aspectRatio: 2 / 3,
              child: item.cover == null
                  ? Container(
                      color: t.colorScheme.surfaceContainerHighest,
                      child: Icon(
                        Icons.menu_book_outlined,
                        size: 22,
                        color: t.colorScheme.onSurfaceVariant,
                      ),
                    )
                  : BookCover(
                      url: item.cover,
                      fit: BoxFit.cover,
                      errorBuilder: (_) => Container(
                        color: t.colorScheme.surfaceContainerHighest,
                        child: Icon(
                          Icons.broken_image_outlined,
                          size: 22,
                          color: t.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: t.textTheme.bodySmall,
          ),
          if (tags.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              tags,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.textTheme.labelSmall?.copyWith(
                color: t.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
