import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../ai/ai_models.dart';
import '../../ai/ai_settings_store.dart';
import '../../ai/shelf_filter.dart';
import '../../core/models.dart';
import '../../local/local_store.dart';
import '../../sources/registry.dart';
import '../../store/stores.dart';
import '../widgets/ai_shelf_sheet.dart';
import '../widgets/book_cover.dart';
import 'ai_settings_page.dart';
import 'detail_page.dart';
import 'downloads_page.dart';
import 'netdisk_import_page.dart';

class ShelfPage extends StatefulWidget {
  const ShelfPage({super.key});

  @override
  State<ShelfPage> createState() => _ShelfPageState();
}

class _ShelfPageState extends State<ShelfPage> {
  bool _onlyFavorite = false;
  bool _importing = false;
  AiShelfPlan? _aiShelfPlan;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: AnimatedBuilder(
          animation: Listenable.merge([
            ShelfStore.instance,
            HistoryStore.instance,
          ]),
          builder: (context, _) {
            final all = ShelfStore.instance.items;
            final items = _visibleItems(all);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                  child: Row(
                    children: [
                      Text(
                        '书架',
                        style: t.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          letterSpacing: 2,
                        ),
                      ),
                      const Spacer(),
                      if (all.isNotEmpty)
                        Text(
                          items.length == all.length
                              ? '${all.length} 部'
                              : '${items.length}/${all.length} 部',
                          style: t.textTheme.bodySmall?.copyWith(
                            color: t.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      IconButton(
                        tooltip: '本地下载',
                        icon: const Icon(
                          Icons.download_for_offline_outlined,
                          size: 20,
                        ),
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const DownloadsPage(),
                          ),
                        ),
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 38,
                          minHeight: 38,
                        ),
                      ),
                      if (all.isNotEmpty)
                        IconButton(
                          tooltip: 'AI 整理书架',
                          icon: const Icon(Icons.auto_awesome, size: 20),
                          onPressed: _openAiShelf,
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 38,
                            minHeight: 38,
                          ),
                        ),
                      const SizedBox(width: 2),
                      TextButton.icon(
                        onPressed: _importing ? null : _showImportMenu,
                        icon: _importing
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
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
                        _chip(
                          t,
                          '全部',
                          !_onlyFavorite && _aiShelfPlan == null,
                          () => setState(() {
                            _onlyFavorite = false;
                            _aiShelfPlan = null;
                          }),
                        ),
                        const SizedBox(width: 8),
                        _chip(
                          t,
                          '收藏 ${all.where((e) => e.favorite).length}',
                          _onlyFavorite && _aiShelfPlan == null,
                          () => setState(() {
                            _onlyFavorite = true;
                            _aiShelfPlan = null;
                          }),
                        ),
                      ],
                    ),
                  ),
                if (_aiShelfPlan != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                      decoration: BoxDecoration(
                        color: t.colorScheme.primaryContainer.withValues(
                          alpha: .32,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.auto_awesome,
                            size: 16,
                            color: t.colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _shelfPlanSummary(_aiShelfPlan!),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: t.textTheme.bodySmall?.copyWith(
                                color: t.colorScheme.onSurface,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () =>
                                setState(() => _aiShelfPlan = null),
                            child: const Text('清除'),
                          ),
                        ],
                      ),
                    ),
                  ),
                Expanded(
                  child: items.isEmpty ? _emptyState(t, all) : _grid(t, items),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  List<ShelfItem> _visibleItems(List<ShelfItem> all) {
    final historyUids = {for (final h in HistoryStore.instance.items) h.uid};
    var items = all.where((item) {
      final plan = _aiShelfPlan;
      if (plan == null) return true;
      return shelfItemMatchesAiPlan(
        item,
        plan,
        hasRead: _itemHasRead(item, historyUids),
        sourceType: _sourceType(item),
      );
    }).toList();
    if (_onlyFavorite) {
      items = items.where((e) => e.favorite).toList();
    }
    return items;
  }

  MediaType? _sourceType(ShelfItem item) {
    if (item.sourceKey == 'local') return MediaType.novel;
    return Sources.byKey(item.sourceKey)?.type;
  }

  bool _itemHasRead(ShelfItem item, Set<String> historyUids) =>
      historyUids.contains(item.uid) ||
      (item.lastChapter ?? '').trim().isNotEmpty;

  String _shelfPlanSummary(AiShelfPlan plan) {
    final parts = <String>[];
    parts.add(switch (plan.mediaType) {
      'comic' => '漫画',
      'novel' => '轻小说',
      _ => '全部',
    });
    if (plan.favorite != null) parts.add(plan.favorite! ? '已收藏' : '未收藏');
    if (plan.read != null) parts.add(plan.read! ? '已读' : '未读');
    if (plan.local != null) parts.add(plan.local! ? '本地导入' : '在线');
    if (plan.keyword.trim().isNotEmpty) parts.add('关键词：${plan.keyword.trim()}');
    if (plan.action == 'favorite') parts.add('批量收藏');
    if (plan.action == 'unfavorite') parts.add('批量取消收藏');
    if (parts.length == 1 && plan.explanation.trim().isNotEmpty) {
      return plan.explanation.trim();
    }
    return 'AI 筛选：${parts.join(' · ')}';
  }

  Widget _emptyState(ThemeData t, List<ShelfItem> all) {
    if (all.isEmpty) return _empty(t, true);
    if (_aiShelfPlan != null) {
      return _empty(
        t,
        false,
        title: '没有符合 AI 条件的书',
        subtitle: '点上方「清除」恢复全部书架',
        icon: Icons.filter_alt_off_outlined,
        action: FilledButton.tonalIcon(
          onPressed: () => setState(() => _aiShelfPlan = null),
          icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
          label: const Text('清除 AI 筛选'),
        ),
      );
    }
    return _empty(
      t,
      false,
      title: _onlyFavorite ? '还没有收藏' : '没有找到书',
      subtitle: _onlyFavorite ? '详情页右上角可以标星' : '',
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
        child: Text(
          label,
          style: t.textTheme.labelMedium?.copyWith(
            color: selected
                ? t.colorScheme.primary
                : t.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  Widget _empty(
    ThemeData t,
    bool shelfEmpty, {
    String? title,
    String? subtitle,
    Widget? action,
    IconData? icon,
  }) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon ??
                (shelfEmpty ? Icons.auto_stories_outlined : Icons.star_border),
            size: 54,
            color: t.colorScheme.onSurfaceVariant.withValues(alpha: .5),
          ),
          const SizedBox(height: 12),
          Text(
            title ?? (shelfEmpty ? '书架还空着' : '还没有收藏'),
            style: t.textTheme.bodyMedium?.copyWith(
              color: t.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle ??
                (shelfEmpty
                    ? '点右上角「导入」选择本地 EPUB / TXT，或粘贴百度 / 夸克分享链接'
                    : '详情页右上角可以标星'),
            textAlign: TextAlign.center,
            style: t.textTheme.bodySmall?.copyWith(
              color: t.colorScheme.onSurfaceVariant.withValues(alpha: .7),
            ),
          ),
          if (action != null) ...[const SizedBox(height: 18), action],
          if (shelfEmpty) ...[
            const SizedBox(height: 18),
            FilledButton.tonalIcon(
              onPressed: _importing ? null : _showImportMenu,
              icon: const Icon(Icons.file_upload_outlined, size: 18),
              label: const Text('导入书籍'),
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
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) =>
                  DetailPage(sourceKey: it.sourceKey, workId: it.id),
            ),
          ),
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
                          ? Container(
                              color: t.colorScheme.surfaceContainerHighest,
                            )
                          : BookCover(
                              url: it.cover,
                              fit: BoxFit.cover,
                              errorBuilder: (_) => Container(
                                color: t.colorScheme.surfaceContainerHighest,
                                child: const Icon(
                                  Icons.broken_image_outlined,
                                  size: 18,
                                ),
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
                            child: const Icon(
                              Icons.star,
                              size: 12,
                              color: Color(0xFFE8C46A),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                it.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: t.textTheme.labelMedium,
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showImportMenu() async {
    if (_importing) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.file_upload_outlined),
              title: const Text('本地 EPUB / TXT'),
              subtitle: const Text('从文件选择器导入'),
              onTap: () => Navigator.pop(ctx, 'local'),
            ),
            ListTile(
              leading: const Icon(Icons.cloud_download_outlined),
              title: const Text('百度 / 夸克分享链接'),
              subtitle: const Text('粘贴网盘链接，解析 TXT / EPUB 并一键导入'),
              onTap: () => Navigator.pop(ctx, 'netdisk'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (choice == 'local') {
      await _importLocalBooks();
    } else if (choice == 'netdisk') {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const NetdiskImportPage()));
    }
  }

  Future<void> _openAiShelf() async {
    final ai = AiSettingsStore.instance;
    if (!ai.configured) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(ai.hasKey ? 'AI 搜索已关闭' : '还没配置 AI'),
          content: Text(
            ai.hasKey
                ? '在「源 → AI 助手」里打开 AI 搜索后再试。'
                : '先在「源 → AI 助手」里填入 DeepSeek API Key，再用 AI 整理书架。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('去设置'),
            ),
          ],
        ),
      );
      if (go == true && mounted) {
        await Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const AiSettingsPage()));
      }
      return;
    }

    final all = ShelfStore.instance.items;
    if (all.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('书架还是空的')));
      }
      return;
    }
    final historyUids = {for (final h in HistoryStore.instance.items) h.uid};
    final summary = <String, int>{
      'total': all.length,
      'favorite': all.where((e) => e.favorite).length,
      'local': all.where((e) => e.sourceKey == 'local').length,
      'read': all.where((e) => _itemHasRead(e, historyUids)).length,
      'comic': all.where((e) => _sourceType(e) == MediaType.comic).length,
      'novel': all.where((e) => _sourceType(e) == MediaType.novel).length,
    };
    final plan = await showModalBottomSheet<AiShelfPlan>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AiShelfSheet(shelfSummary: summary),
    );
    if (plan == null || !mounted) return;
    await _applyAiShelfPlan(plan);
  }

  Future<void> _applyAiShelfPlan(AiShelfPlan plan) async {
    final all = ShelfStore.instance.items;
    final historyUids = {for (final h in HistoryStore.instance.items) h.uid};
    final matches = all
        .where(
          (item) => shelfItemMatchesAiPlan(
            item,
            plan,
            hasRead: _itemHasRead(item, historyUids),
            sourceType: _sourceType(item),
          ),
        )
        .toList();
    final desired = plan.action == 'favorite'
        ? true
        : plan.action == 'unfavorite'
        ? false
        : null;
    if (desired != null) {
      final targets = <String>[
        for (final item in matches)
          if (item.favorite != desired) item.uid,
      ];
      if (targets.isNotEmpty) {
        final label = desired ? '收藏' : '取消收藏';
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('批量$label？'),
            content: Text('将把 ${targets.length} 部作品${label}。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('确认'),
              ),
            ],
          ),
        );
        if (ok != true || !mounted) return;
        await ShelfStore.instance.setFavorites(targets, desired);
        if (!mounted) return;
        final displayPlan = _displayPlanAfterAction(plan);
        setState(() {
          _aiShelfPlan = displayPlan.hasFilter ? displayPlan : null;
          _onlyFavorite = false;
        });
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('已$label ${targets.length} 部')));
        return;
      }
      if (!mounted) return;
      final displayPlan = _displayPlanAfterAction(plan);
      setState(() {
        _aiShelfPlan = displayPlan.hasFilter ? displayPlan : null;
        _onlyFavorite = false;
      });
      if (matches.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '符合条件的 ${matches.length} 部已经是${desired ? '已收藏' : '未收藏'}状态',
            ),
          ),
        );
      }
      return;
    }

    if (!mounted) return;
    setState(() {
      _aiShelfPlan = plan;
      _onlyFavorite = false;
    });
    if (matches.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('没有符合这个条件的书')));
    }
  }

  AiShelfPlan _displayPlanAfterAction(AiShelfPlan plan) {
    var favorite = plan.favorite;
    if (plan.action == 'favorite' && favorite == false) favorite = null;
    if (plan.action == 'unfavorite' && favorite == true) favorite = null;
    return AiShelfPlan(
      mediaType: plan.mediaType,
      favorite: favorite,
      read: plan.read,
      local: plan.local,
      keyword: plan.keyword,
      action: 'none',
      explanation: plan.explanation,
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('打不开文件选择器：${_shortError(e)}')));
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
        await ShelfStore.instance.add(
          ShelfItem(
            sourceKey: 'local',
            id: meta.id,
            title: meta.title,
            cover: meta.cover,
            author: meta.author,
          ),
        );
        ok++;
      } catch (e) {
        errors.add('${file.name}：${_shortError(e)}');
      }
    }
    if (!mounted) return;
    setState(() {
      _importing = false;
      if (ok > 0) {
        _onlyFavorite = false;
        _aiShelfPlan = null;
      }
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
