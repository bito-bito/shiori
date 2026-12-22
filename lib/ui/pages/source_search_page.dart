import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/source.dart';
import '../../sources/registry.dart';
import '../../store/stores.dart';
import '../widgets/search_item_card.dart';
import 'detail_page.dart';

/// 单个站点内的搜索结果页：从聚合搜索结果或详情页的标签进入。
class SourceSearchPage extends StatefulWidget {
  const SourceSearchPage({
    super.key,
    required this.sourceKey,
    this.initialKeyword = '',
    this.initialScope,
  });

  final String sourceKey;
  final String initialKeyword;

  /// 从详情页标签进入时指定字段范围（例如作者标签 -> 作者）。
  final SearchScope? initialScope;

  @override
  State<SourceSearchPage> createState() => _SourceSearchPageState();
}

class _SourceSearchPageState extends State<SourceSearchPage> {
  late final TextEditingController _controller;
  final _scroll = ScrollController();
  Source? _source;

  final _items = <SearchItem>[];
  int _page = 1;
  int? _maxPage;
  bool _hasMore = false;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;

  List<SourceSearchOption> _options = const [];
  List<String> _selected = const [];
  late SearchScope _scope;

  @override
  void initState() {
    super.initState();
    _scope = widget.initialScope ?? SearchPrefsStore.instance.searchScope;
    _controller = TextEditingController(text: widget.initialKeyword);
    _source = Sources.byKey(widget.sourceKey);
    _scroll.addListener(_onScroll);
    _loadOptions();
    _search(reset: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.pixels >= position.maxScrollExtent - 320) {
      _search(reset: false);
    }
  }

  Future<void> _loadOptions() async {
    final source = _source;
    if (source == null) return;
    try {
      final options = await source.searchOptions();
      if (!mounted) return;
      setState(() {
        _options = options;
        _selected = [for (final group in options) group.defaultValue];
      });
    } catch (_) {}
  }

  Future<void> _search({required bool reset}) async {
    final source = _source;
    if (source == null) {
      if (mounted) {
        setState(() {
          _error = '源不存在';
          _loading = false;
        });
      }
      return;
    }
    final keyword = _controller.text.trim();
    if (keyword.isEmpty) {
      if (mounted) {
        setState(() {
          _items.clear();
          _page = 1;
          _maxPage = null;
          _hasMore = false;
          _error = '请输入关键词';
          _loading = false;
        });
      }
      return;
    }
    if (!reset && (_loading || _loadingMore || !_hasMore)) return;

    final nextPage = reset ? 1 : _page + 1;
    setState(() {
      if (reset) {
        _loading = true;
        _loadingMore = false;
        _items.clear();
        _page = 1;
        _maxPage = null;
        _hasMore = false;
        _error = null;
      } else {
        _loadingMore = true;
      }
    });

    try {
      final result = await source.searchPageScoped(
        keyword,
        page: nextPage,
        options: _selected.isEmpty ? null : _selected,
        scope: _scope,
      );
      if (!mounted) return;
      final seen = <String>{};
      if (!reset) {
        for (final item in _items) {
          seen.add(item.id);
        }
      }
      final newItems = <SearchItem>[];
      for (final item in result.items) {
        if (seen.add(item.id)) newItems.add(item);
      }
      final maxPage = result.maxPage;
      final hasMore = maxPage != null
          ? nextPage < maxPage && newItems.isNotEmpty
          : newItems.isNotEmpty;
      setState(() {
        _items.addAll(newItems);
        _page = nextPage;
        _maxPage = maxPage;
        _hasMore = hasMore;
        _loading = false;
        _loadingMore = false;
        _error = null;
      });
      if (reset && _scroll.hasClients) {
        _scroll.jumpTo(0);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
      });
      if (reset) {
        setState(() => _error = '$e');
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('加载下一页失败：$e')),
        );
      }
    }
  }

  Future<void> _openOptions() async {
    if (_options.isEmpty) return;
    final working = List<String>.from(_selected);
    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final t = Theme.of(ctx);
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '搜索选项',
                          style: t.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭',
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(ctx, false),
                      ),
                    ],
                  ),
                  for (var gi = 0; gi < _options.length; gi++)
                    if (_options[gi].values.isNotEmpty) ...[
                      Text(
                        _options[gi].label.isEmpty
                            ? '选项 ${gi + 1}'
                            : _options[gi].label,
                        style: t.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final value in _options[gi].values)
                            ChoiceChip(
                              label: Text(value.label),
                              selected: working[gi] == value.value,
                              onSelected: (_) => setSheet(
                                () => working[gi] = value.value,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                    ],
                  Row(
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('取消'),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('应用'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (applied == true && mounted) {
      setState(() => _selected = List<String>.from(working));
      await _search(reset: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final source = _source;
    final hasOptions = _options.any((o) => o.values.isNotEmpty);
    final pageText = _maxPage != null
        ? '第 $_page / $_maxPage 页'
        : '第 $_page 页';

    return Scaffold(
      appBar: AppBar(
        title: Text(source?.name ?? '站点搜索'),
        actions: [
          if (hasOptions)
            IconButton(
              tooltip: '搜索选项',
              icon: const Icon(Icons.tune),
              onPressed: _openOptions,
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
            child: TextField(
              controller: _controller,
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _search(reset: true),
              decoration: InputDecoration(
                hintText: '在「${source?.name ?? '站点'}」搜索',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_controller.text.isNotEmpty)
                      IconButton(
                        tooltip: '清空',
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () {
                          _controller.clear();
                          setState(() {});
                        },
                      ),
                    IconButton(
                      tooltip: '搜索',
                      icon: const Icon(Icons.arrow_forward, size: 18),
                      onPressed: () => _search(reset: true),
                    ),
                  ],
                ),
                filled: true,
                fillColor:
                    t.colorScheme.surfaceContainerHighest.withValues(alpha: .35),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          if (source != null && source.supportsSearchScope)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '搜索范围',
                    style: t.textTheme.bodySmall?.copyWith(
                      color: t.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final scope in SearchScope.values)
                        ChoiceChip(
                          label: Text(scope.label),
                          selected: _scope == scope,
                          showCheckmark: false,
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          onSelected: (_) {
                            if (_scope == scope) return;
                            setState(() => _scope = scope);
                            _search(reset: true);
                          },
                        ),
                    ],
                  ),
                  if (_scope == SearchScope.all ||
                      _scope == SearchScope.author) ...[
                    const SizedBox(height: 4),
                    Text(
                      _scope == SearchScope.all
                          ? '会同时查综合、作品、作者、标签、角色并合并去重；作者名还会补查包含匹配'
                          : '作者范围会补查作者名的包含匹配（例如 Kawa 可找到 KawaGawa）',
                      style: t.textTheme.bodySmall?.copyWith(
                        color: t.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          if (!_loading && _items.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Row(
                children: [
                  Text(
                    pageText,
                    style: t.textTheme.bodySmall
                        ?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
                  const Spacer(),
                  Text(
                    '已加载 ${_items.length} 部',
                    style: t.textTheme.bodySmall
                        ?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          Expanded(child: _buildBody(t)),
          if (_hasMore)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: _loadingMore
                        ? null
                        : () => _search(reset: false),
                    icon: _loadingMore
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.expand_more),
                    label: Text(
                      _maxPage != null
                          ? '加载下一页（${_page + 1}/$_maxPage）'
                          : '加载更多',
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBody(ThemeData t) {
    if (_loading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(36),
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.cloud_off,
                size: 40,
                color: t.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 10),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: t.textTheme.bodySmall
                    ?.copyWith(color: t.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 14),
              OutlinedButton(
                onPressed: () => _search(reset: true),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    if (_items.isEmpty) {
      return Center(
        child: Text(
          '没有找到结果',
          style: t.textTheme.bodyMedium
              ?.copyWith(color: t.colorScheme.onSurfaceVariant),
        ),
      );
    }
    return GridView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 140,
        childAspectRatio: 0.47,
        crossAxisSpacing: 8,
        mainAxisSpacing: 14,
      ),
      itemCount: _items.length,
      itemBuilder: (context, index) {
        final item = _items[index];
        return SearchItemCard(
          item: item,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => DetailPage(
                sourceKey: item.sourceKey,
                workId: item.id,
              ),
            ),
          ),
        );
      },
    );
  }
}
