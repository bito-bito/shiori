import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models.dart';
import '../../sources/registry.dart';
import '../../store/stores.dart';
import '../widgets/book_cover.dart';
import 'detail_page.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  bool _selecting = false;
  final Set<String> _selected = <String>{};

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
                _header(t, items),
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

  Widget _header(ThemeData t, List<HistoryItem> items) {
    if (_selecting) {
      final allSelected = items.isNotEmpty &&
          items.every((e) => _selected.contains(e.uid));
      return Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
        child: Row(
          children: [
            IconButton(
              tooltip: '退出多选',
              icon: const Icon(Icons.close),
              onPressed: _exitSelection,
            ),
            Text(
              '已选 ${_selected.length}',
              style: t.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            TextButton(
              onPressed: items.isEmpty
                  ? null
                  : () {
                      setState(() {
                        if (allSelected) {
                          _selected.clear();
                        } else {
                          _selected.addAll(items.map((e) => e.uid));
                        }
                      });
                    },
              child: Text(allSelected ? '取消全选' : '全选'),
            ),
            IconButton(
              tooltip: '删除所选',
              icon: const Icon(Icons.delete_outline),
              onPressed: _selected.isEmpty ? null : _confirmDeleteSelected,
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
      child: Row(
        children: [
          Text(
            '历史',
            style: t.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: 2,
            ),
          ),
          const Spacer(),
          if (items.isNotEmpty) ...[
            IconButton(
              tooltip: '多选',
              icon: const Icon(Icons.checklist),
              onPressed: _enterSelection,
            ),
            IconButton(
              tooltip: '清空历史',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: _confirmClear,
            ),
          ],
        ],
      ),
    );
  }

  Widget _empty(ThemeData t) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.history,
            size: 52,
            color: t.colorScheme.onSurfaceVariant.withValues(alpha: .45),
          ),
          const SizedBox(height: 12),
          Text(
            '还没有阅读记录',
            style: t.textTheme.bodyMedium?.copyWith(
              color: t.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _grid(ThemeData t, List<HistoryItem> items) {
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        childAspectRatio: 0.50,
        crossAxisSpacing: 10,
        mainAxisSpacing: 16,
      ),
      itemCount: items.length,
      itemBuilder: (context, i) => _card(t, items[i]),
    );
  }

  Widget _card(ThemeData t, HistoryItem it) {
    final selected = _selected.contains(it.uid);
    final sourceName = Sources.byKey(it.sourceKey)?.name ?? it.sourceKey;
    final subtitle = '$sourceName · ${_relativeTime(it.readAt)}';

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (_selecting) {
          _toggle(it.uid);
        } else {
          _open(it);
        }
      },
      onLongPress: () {
        if (!_selecting) {
          HapticFeedback.mediumImpact();
          setState(() {
            _selecting = true;
            _selected.add(it.uid);
          });
        } else {
          _toggle(it.uid);
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (it.cover == null || it.cover!.isEmpty)
                    _coverPlaceholder(t)
                  else
                    BookCover(
                      url: it.cover!,
                      fit: BoxFit.cover,
                      errorBuilder: (_) => _coverPlaceholder(t),
                    ),
                  if (selected)
                    Container(
                      color: t.colorScheme.primary.withValues(alpha: .24),
                    ),
                  if (_selecting)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: _checkBadge(t, selected),
                    ),
                  if (it.chapterTitle != null && it.chapterTitle!.trim().isNotEmpty)
                    Positioned(
                      left: 6,
                      bottom: 6,
                      right: 6,
                      child: _chapterBadge(t, it.chapterTitle!.trim()),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 36,
            child: Text(
              it.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: t.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                height: 1.25,
              ),
            ),
          ),
          const SizedBox(height: 2),
          SizedBox(
            height: 16,
            child: Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.textTheme.labelSmall?.copyWith(
                color: t.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _coverPlaceholder(ThemeData t) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            t.colorScheme.surfaceContainerHighest,
            t.colorScheme.surfaceContainerHigh,
          ],
        ),
      ),
      child: Icon(
        Icons.menu_book_outlined,
        size: 40,
        color: t.colorScheme.onSurfaceVariant.withValues(alpha: .35),
      ),
    );
  }

  Widget _chapterBadge(ThemeData t, String title) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: .58),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Colors.white, fontSize: 10),
      ),
    );
  }

  Widget _checkBadge(ThemeData t, bool selected) {
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected
            ? t.colorScheme.primary
            : Colors.black.withValues(alpha: .42),
        border: Border.all(
          color: selected ? t.colorScheme.onPrimary : Colors.white,
          width: 1.5,
        ),
      ),
      child: selected
          ? Icon(Icons.check, size: 16, color: t.colorScheme.onPrimary)
          : null,
    );
  }

  void _open(HistoryItem it) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DetailPage(sourceKey: it.sourceKey, workId: it.id),
      ),
    );
  }

  void _toggle(String uid) {
    setState(() {
      if (!_selected.remove(uid)) _selected.add(uid);
    });
  }

  void _enterSelection() {
    setState(() {
      _selecting = true;
      _selected.clear();
    });
  }

  void _exitSelection() {
    setState(() {
      _selecting = false;
      _selected.clear();
    });
  }

  Future<void> _confirmDeleteSelected() async {
    final uids = _selected.toSet();
    if (uids.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除历史记录'),
        content: Text('会删除选中的 ${uids.length} 条阅读记录，书架和进度不受影响。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await HistoryStore.instance.removeMany(uids);
    if (!mounted) return;
    setState(() {
      _selected.removeAll(uids);
      if (_selected.isEmpty) _selecting = false;
    });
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

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空历史'),
        content: const Text('会删除全部阅读记录，书架和进度不受影响。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await HistoryStore.instance.clear();
    if (!mounted) return;
    setState(() {
      _selected.clear();
      _selecting = false;
    });
  }
}
