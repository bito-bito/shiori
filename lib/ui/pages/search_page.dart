import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/source.dart';
import '../../sources/registry.dart';
import '../../store/stores.dart';
import 'detail_page.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _controller = TextEditingController();
  final List<SearchItem> _items = [];
  bool _loading = false;
  bool _searched = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final kw = _controller.text.trim();
    if (kw.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
      _items.clear();
      _searched = true;
    });

    final enabled = Sources.all
        .where((s) => SourceRegistry.instance.isEnabled(s.key))
        .toList();

    final collected = <SearchItem>[];
    final errors = <String>[];
    // 并发请求所有源；单个源失败不影响其它源。
    await Future.wait(enabled.map((s) async {
      try {
        final r = await s.search(kw);
        collected.addAll(r);
      } on SourceException catch (e) {
        errors.add('${s.name}: ${e.message}');
      } catch (e) {
        errors.add('${s.name}: $e');
      }
    }));

    if (!mounted) return;
    setState(() {
      _items
        ..clear()
        ..addAll(collected);
      _error = errors.isEmpty ? null : errors.join('\n');
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Row(
                children: [
                  Text('发现', style: t.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700, letterSpacing: 2)),
                  const Spacer(),
                  Text('${Sources.all.length} 个源',
                      style: t.textTheme.bodySmall?.copyWith(
                        color: t.colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                controller: _controller,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  hintText: '搜漫画、轻小说…',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.arrow_forward),
                    onPressed: _search,
                  ),
                  filled: true,
                  fillColor: t.colorScheme.surfaceContainerHighest.withValues(alpha: .35),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                child: Text(_error!, style: t.textTheme.bodySmall?.copyWith(
                  color: t.colorScheme.error)),
              ),
            Expanded(child: _buildBody(t)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(ThemeData t) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (!_searched) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.travel_explore, size: 56,
                color: t.colorScheme.onSurfaceVariant.withValues(alpha: .5)),
            const SizedBox(height: 12),
            Text('输入关键词，跨源搜索', style: t.textTheme.bodyMedium?.copyWith(
              color: t.colorScheme.onSurfaceVariant)),
          ],
        ),
      );
    }
    if (_items.isEmpty) {
      return Center(child: Text('没有结果', style: t.textTheme.bodyMedium?.copyWith(
        color: t.colorScheme.onSurfaceVariant)));
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: _items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        final it = _items[i];
        return _ResultTile(
          item: it,
          onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => DetailPage(sourceKey: it.sourceKey, workId: it.id),
          )),
        );
      },
    );
  }
}

class _ResultTile extends StatelessWidget {
  const _ResultTile({required this.item, required this.onTap});

  final SearchItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: t.colorScheme.surfaceContainerHighest.withValues(alpha: .28),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 68,
                height: 96,
                child: item.cover == null
                    ? Container(color: t.colorScheme.surfaceContainerHighest)
                    : Image.network(
                        item.cover!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          color: t.colorScheme.surfaceContainerHighest,
                          child: const Icon(Icons.broken_image_outlined, size: 18),
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: t.textTheme.titleSmall),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final tag in item.tags.take(3))
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: t.colorScheme.primary.withValues(alpha: .16),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(tag, style: t.textTheme.labelSmall?.copyWith(
                            color: t.colorScheme.primary)),
                        ),
                    ],
                  ),
                  if (item.description != null && item.description!.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(item.description!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: t.textTheme.bodySmall?.copyWith(
                          color: t.colorScheme.onSurfaceVariant)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
