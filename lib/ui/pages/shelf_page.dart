import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../local/local_store.dart';
import '../../store/stores.dart';
import '../widgets/book_cover.dart';
import 'detail_page.dart';

class ShelfPage extends StatefulWidget {
  const ShelfPage({super.key});

  @override
  State<ShelfPage> createState() => _ShelfPageState();
}

class _ShelfPageState extends State<ShelfPage> {
  bool _onlyFavorite = false;
  bool _importing = false;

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
                       const SizedBox(width: 2),
                       TextButton.icon(
                         onPressed: _importing ? null : _importLocalBooks,
                         icon: _importing
                             ? const SizedBox(
                                 width: 15,
                                 height: 15,
                                 child: CircularProgressIndicator(strokeWidth: 2),
                               )
                             : const Icon(Icons.file_upload_outlined, size: 17),
                         label: Text(_importing ? '导入中' : '导入'),
                         style: TextButton.styleFrom(
                           padding: const EdgeInsets.symmetric(horizontal: 8),
                           minimumSize: const Size(0, 36),
                           tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                         ),
                       ),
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
          Text(shelfEmpty ? '点右上角「导入」选择 EPUB / TXT，或去「发现」搜一本' : '详情页右上角可以标星',
              textAlign: TextAlign.center,
              style: t.textTheme.bodySmall?.copyWith(
                color: t.colorScheme.onSurfaceVariant.withValues(alpha: .7))),
          if (shelfEmpty) ...[
            const SizedBox(height: 18),
            FilledButton.tonalIcon(
              onPressed: _importing ? null : _importLocalBooks,
              icon: const Icon(Icons.file_upload_outlined, size: 18),
              label: const Text('导入 EPUB / TXT'),
            ),
          ],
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
                          : BookCover(
                              url: it.cover,
                              fit: BoxFit.cover,
                              errorBuilder: (_) => Container(
                                color: t.colorScheme.surfaceContainerHighest,
                                child: const Icon(Icons.broken_image_outlined, size: 18),
                              ),
                            ),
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

  Future<void> _importLocalBooks() async {
    if (_importing) return;
    const group = XTypeGroup(
      label: '电子书',
      extensions: ['epub', 'txt'],
      uniformTypeIdentifiers: ['org.idpf.epub-container', 'public.plain-text'],
    );
    List<XFile> files;
    try {
      files = await openFiles(acceptedTypeGroups: const [group]);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('打不开文件选择器：${_shortError(e)}')),
      );
      return;
    }
    if (files.isEmpty) return;
    setState(() => _importing = true);
    var ok = 0;
    final errors = <String>[];
    for (final file in files) {
      try {
        final bytes = await file.readAsBytes();
        final meta = await LocalBookStore.instance.importBook(
          fileName: file.name,
          bytes: bytes,
        );
        await ShelfStore.instance.add(ShelfItem(
          sourceKey: 'local',
          id: meta.id,
          title: meta.title,
          cover: meta.cover,
          author: meta.author,
        ));
        ok++;
      } catch (e) {
        errors.add('${file.name}：${_shortError(e)}');
      }
    }
    if (!mounted) return;
    setState(() {
      _importing = false;
      if (ok > 0) _onlyFavorite = false;
    });
    final msg = errors.isEmpty
        ? '已导入 $ok 本并加入书架'
        : ok > 0
            ? '已导入 $ok 本；${errors.length} 本失败：${errors.first}'
            : '导入失败：${errors.first}';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 4)),
    );
  }

  String _shortError(Object e) {
    final s = e.toString();
    return s.startsWith('FormatException: ')
        ? s.substring('FormatException: '.length)
        : s;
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
