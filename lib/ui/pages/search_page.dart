import 'package:flutter/material.dart';

import '../../ai/ai_models.dart';
import '../../ai/ai_settings_store.dart';
import '../../core/models.dart';
import '../../core/source.dart';
import '../../sources/registry.dart';
import '../../store/stores.dart';
import '../widgets/ai_search_sheet.dart';
import '../widgets/search_item_card.dart';
import 'ai_settings_page.dart';
import 'detail_page.dart';
import 'search_sources_page.dart';
import 'source_search_page.dart';

/// 搜索页（发现 Tab）。
///
/// 参考 Venera / 漫阅的搜索主页：
///   - 搜索于：我的书库 / 在线 / 聚合搜索
///   - 聚合搜索：搜索来源与选项（源 chips + 管理搜索源）
///   - 搜索历史
///   - 结果按源分组展示，不混在一起
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SourceFailure {
  _SourceFailure({required this.source, required this.message});

  final Source source;
  final String message;
}

class _SourceGroup {
  _SourceGroup({required this.source, required this.items, this.maxPage});

  final Source source;
  final List<SearchItem> items;
  final int? maxPage;
}

class _SearchPageState extends State<SearchPage> {
  final _controller = TextEditingController();
  final Set<String> _collapsed = <String>{};

  bool _searched = false;
  bool _loading = false;
  bool _sourcesOpen = true;
  bool _noSources = false;
  String _keyword = '';
  int _requestSeq = 0;

  List<_SourceGroup> _groups = <_SourceGroup>[];
  List<_SourceFailure> _failures = <_SourceFailure>[];
  List<ShelfItem> _shelf = <ShelfItem>[];

  SearchPrefsStore get _prefs => SearchPrefsStore.instance;

  @override
  void initState() {
    super.initState();
    SourceRegistry.instance.addListener(_onExternalChanged);
    SearchPrefsStore.instance.addListener(_onExternalChanged);
    if (!_prefs.selectionInitialized && _prefs.loaded) {
      final keys = Sources.searchableAll
          .where((s) => SourceRegistry.instance.isEnabled(s.key))
          .map((s) => s.key)
          .toSet();
      _prefs.setSelectedSources(keys);
    }
  }

  void _onExternalChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    SourceRegistry.instance.removeListener(_onExternalChanged);
    SearchPrefsStore.instance.removeListener(_onExternalChanged);
    _controller.dispose();
    super.dispose();
  }

  bool get _isLibrary => _prefs.scope == 'library';
  bool _failuresOpen = false;

  // ------------------------------------------------------------ 交互

  bool _mediaMatches(Source s, [String? media]) {
    final m = media ?? _prefs.mediaType;
    if (m == 'comic') return s.type == MediaType.comic;
    if (m == 'novel') return s.type == MediaType.novel;
    return true;
  }

  bool _shelfMediaOk(String sourceKey) {
    if (_prefs.mediaType == 'all') return true;
    final s = Sources.byKey(sourceKey);
    return s != null && _mediaMatches(s);
  }

  void _setMediaType(String type) {
    if (_prefs.mediaType == type) return;
    _prefs.setMediaType(type);
    if (_prefs.scope == 'online') {
      final enabled = Sources.searchableAll
          .where((s) =>
              SourceRegistry.instance.isEnabled(s.key) && _mediaMatches(s, type))
          .toList();
      if (enabled.isNotEmpty) {
        final selected = _prefs.selectedSources;
        final keep = enabled.where((s) => selected.contains(s.key)).toList();
        _prefs
            .setSelectedSources({(keep.isNotEmpty ? keep.first : enabled.first).key});
      }
    }
    setState(() {});
  }

  void _setScope(String scope) {
    if (_prefs.scope == scope) return;
    _prefs.setScope(scope);
    final enabled = Sources.searchableAll
        .where((s) =>
            SourceRegistry.instance.isEnabled(s.key) && _mediaMatches(s))
        .toList();
    if (scope == 'online' && enabled.isNotEmpty) {
      final selected = _prefs.selectedSources;
      final keep = enabled.where((s) => selected.contains(s.key)).toList();
      _prefs.setSelectedSources({(keep.isNotEmpty ? keep.first : enabled.first).key});
    } else if (scope == 'aggregate' && _prefs.selectedSources.isEmpty) {
      _prefs.setSelectedSources(enabled.map((s) => s.key).toSet());
    }
    setState(() {});
  }

  void _onSourceTap(Source s) {
    if (_prefs.scope == 'online') {
      _prefs.setSelectedSources({s.key});
    } else {
      _prefs.toggleSource(s.key);
    }
    setState(() {});
  }

  /// 聚合搜索：把当前筛选出来的源全部选中或取消，保留其它筛选条件下的选择。
  void _setAllVisibleSources(List<Source> sources, bool select) {
    if (sources.isEmpty) return;
    final visible = sources.map((s) => s.key).toSet();
    final current = _prefs.selectedSources;
    final next = select ? current.union(visible) : current.difference(visible);
    _prefs.setSelectedSources(next);
    setState(() {});
  }

  Future<void> _openAiSearch() async {
    final ai = AiSettingsStore.instance;
    if (!ai.configured) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(ai.hasKey ? 'AI 搜索已关闭' : '还没配置 AI 搜索'),
          content: Text(
            ai.hasKey
                ? '在「源 → AI 设置」里打开 AI 搜索后再试。'
                : '先在「源 → AI 设置」里填入 DeepSeek API Key，再回来用自然语言搜索。',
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
        await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const AiSettingsPage()),
        );
      }
      return;
    }

    final enabled = Sources.searchableAll
        .where((s) => SourceRegistry.instance.isEnabled(s.key))
        .toList();
    if (enabled.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('还没有启用的搜索源')),
        );
      }
      return;
    }

    final plan = await showModalBottomSheet<AiSearchPlan>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AiSearchSheet(
        sources: enabled,
        currentMediaType: _prefs.mediaType,
        currentSourceKeys: _prefs.selectedSources,
      ),
    );
    if (plan == null || !mounted) return;
    await _applyAiPlan(plan, enabled);
  }

  Future<void> _applyAiPlan(AiSearchPlan plan, List<Source> enabled) async {
    final keyword = plan.keyword.trim();
    if (keyword.isEmpty) return;
    final matching = enabled
        .where((s) => plan.mediaType == 'all' || s.type.name == plan.mediaType)
        .toList();
    if (matching.isEmpty) {
      if (mounted) {
        final label = plan.mediaType == 'novel'
            ? '轻小说'
            : plan.mediaType == 'comic'
                ? '漫画'
                : '搜索';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('没有启用的$label源')),
        );
      }
      return;
    }
    final matchingKeys = matching.map((s) => s.key).toSet();
    final picked = <String>{
      for (final key in plan.sourceKeys)
        if (matchingKeys.contains(key)) key,
    };

    await _prefs.setScope('aggregate');
    await _prefs.setMediaType(plan.mediaType);
    if (picked.isNotEmpty) {
      await _prefs.setSelectedSources(picked);
    } else {
      final currentMatching = _prefs.selectedSources.intersection(matchingKeys);
      await _prefs.setSelectedSources(
        currentMatching.isNotEmpty ? currentMatching : matchingKeys,
      );
    }
    if (!mounted) return;
    _controller.text = keyword;
    _controller.selection = TextSelection.collapsed(offset: keyword.length);
    await _runSearch(keyword);
  }

  List<Source> _candidateSources() {
    final enabled = Sources.searchableAll
        .where((s) =>
            SourceRegistry.instance.isEnabled(s.key) && _mediaMatches(s))
        .toList();
    var picked =
        enabled.where((s) => _prefs.selectedSources.contains(s.key)).toList();
    if (!_prefs.selectionInitialized) picked = enabled;
    if (_prefs.scope == 'online' && picked.length > 1) picked = [picked.first];
    return picked;
  }

  void _resetSearch() {
    setState(() {
      _requestSeq++;
      _searched = false;
      _loading = false;
      _keyword = '';
      _groups = <_SourceGroup>[];
      _failures = <_SourceFailure>[];
      _shelf = <ShelfItem>[];
      _noSources = false;
    });
  }

  Future<void> _runSearch([String? keyword]) async {
    final kw = (keyword ?? _controller.text).trim();
    if (kw.isEmpty) return;
    if (_controller.text != kw) _controller.text = kw;
    FocusScope.of(context).unfocus();
    // 历史记录异步落盘，不阻塞搜索结果。
    _prefs.addHistory(kw);
    if (!mounted) return;

    final seq = ++_requestSeq;
    setState(() {
      _searched = true;
      _loading = true;
      _keyword = kw;
      _groups = <_SourceGroup>[];
      _failures = <_SourceFailure>[];
      _shelf = <ShelfItem>[];
      _noSources = false;
      _failuresOpen = false;
      _collapsed.clear();
    });

    if (_isLibrary) {
      final k = kw.toLowerCase();
      final items = ShelfStore.instance.items
          .where((e) =>
              _shelfMediaOk(e.sourceKey) &&
              (e.title.toLowerCase().contains(k) ||
                  (e.author ?? '').toLowerCase().contains(k)))
          .toList();
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _shelf = items;
        _loading = false;
      });
      return;
    }

    final sources = _candidateSources();
    final groups = <_SourceGroup>[];
    final failures = <_SourceFailure>[];
    await Future.wait(sources.map((s) async {
      try {
        final result = await s.searchPage(kw);
        groups.add(_SourceGroup(
          source: s,
          items: result.items,
          maxPage: result.maxPage,
        ));
      } on SourceException catch (e) {
        failures.add(_SourceFailure(source: s, message: e.message));
      } catch (e) {
        failures.add(_SourceFailure(source: s, message: '$e'));
      }
    }));
    groups.sort((a, b) =>
        Sources.all.indexOf(a.source).compareTo(Sources.all.indexOf(b.source)));
    if (!mounted || seq != _requestSeq) return;
    setState(() {
      _groups = groups.where((g) => g.items.isNotEmpty).toList();
      _failures = failures;
      _noSources = sources.isEmpty;
      _loading = false;
    });
  }

  Future<void> _disableFailedSources() async {
    final failed = List<_SourceFailure>.from(_failures);
    if (failed.isEmpty) return;
    for (final f in failed) {
      await SourceRegistry.instance.setEnabled(f.source.key, false);
    }
    if (!mounted) return;
    setState(() {
      _failures = <_SourceFailure>[];
      _failuresOpen = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已禁用 ${failed.length} 个失败源（可在「管理搜索源」里重新勾选）')),
    );
    if (!_isLibrary) {
      await _runSearch(_keyword);
    }
  }

  Future<void> _openManageSources() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SearchSourcesPage(mediaType: _prefs.mediaType),
      ),
    );
    if (!mounted) return;
    final enabledKeys = Sources.searchableAll
        .where((s) => SourceRegistry.instance.isEnabled(s.key))
        .map((s) => s.key)
        .toSet();
    final filtered = _prefs.selectedSources.intersection(enabledKeys);
    if (filtered.length != _prefs.selectedSources.length) {
      await _prefs.setSelectedSources(filtered);
    }
    if (mounted) setState(() {});
  }

  // ------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _header(t),
            _searchField(t),
            Expanded(child: _searched ? _buildResults(t) : _buildConfig(t)),
          ],
        ),
      ),
    );
  }

  Widget _header(ThemeData t) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
      child: Row(
        children: [
          if (_searched)
            IconButton(
              tooltip: '返回搜索设置',
              icon: const Icon(Icons.arrow_back),
              onPressed: _resetSearch,
            )
          else
            const SizedBox(width: 12),
          Expanded(
            child: Text(
              _searched ? '搜索' : '发现',
              style: t.textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 2),
            ),
          ),
          if (!_searched)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Text(
                '${Sources.searchableAll.length} 个源',
                style: t.textTheme.bodySmall
                    ?.copyWith(color: t.colorScheme.onSurfaceVariant),
              ),
            ),
          if (!_isLibrary)
            IconButton(
              tooltip: 'AI 搜索',
              icon: const Icon(Icons.auto_awesome),
              onPressed: _openAiSearch,
            ),
          IconButton(
            tooltip: '搜索',
            icon: const Icon(Icons.search),
            onPressed: _runSearch,
          ),
        ],
      ),
    );
  }

  Widget _searchField(ThemeData t) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: TextField(
        controller: _controller,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => _runSearch(),
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          hintText: '搜漫画、轻小说…',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: '清空',
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    _controller.clear();
                    setState(() {});
                  },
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
    );
  }

  Widget _buildConfig(ThemeData t) {
    final prefs = _prefs;
    final sources = Sources.searchableAll
        .where((s) =>
            SourceRegistry.instance.isEnabled(s.key) && _mediaMatches(s))
        .toList();
    final history = prefs.history;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        Text('搜索内容', style: t.textTheme.titleSmall),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'all', label: Text('全部')),
              ButtonSegment(value: 'comic', label: Text('漫画')),
              ButtonSegment(value: 'novel', label: Text('小说')),
            ],
            selected: {prefs.mediaType},
            showSelectedIcon: false,
            onSelectionChanged: (s) => _setMediaType(s.first),
          ),
        ),
        const SizedBox(height: 16),
        Text('搜索于', style: t.textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _scopeChip(t, 'library', '我的书库'),
            _scopeChip(t, 'online', '在线'),
            _scopeChip(t, 'aggregate', '聚合搜索'),
          ],
        ),
        if (prefs.scope != 'library') ...[
          const SizedBox(height: 14),
          _sourcesPanel(t, sources, prefs.selectedSources),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Icon(Icons.history, size: 18, color: t.colorScheme.onSurfaceVariant),
            const SizedBox(width: 8),
            Text('搜索历史', style: t.textTheme.titleSmall),
            const Spacer(),
            if (history.isNotEmpty)
              TextButton(
                onPressed: () {
                  prefs.clearHistory();
                  setState(() {});
                },
                child: const Text('清空'),
              ),
          ],
        ),
        if (history.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10, left: 2),
            child: Text(
              '还没有搜索记录',
              style: t.textTheme.bodySmall
                  ?.copyWith(color: t.colorScheme.onSurfaceVariant),
            ),
          )
        else
          for (final kw in history)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: const Icon(Icons.history, size: 18),
              title: Text(kw, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                tooltip: '删除',
                icon: const Icon(Icons.close, size: 18),
                onPressed: () {
                  prefs.removeHistory(kw);
                  setState(() {});
                },
              ),
              onTap: () => _runSearch(kw),
            ),
      ],
    );
  }

  Widget _scopeChip(ThemeData t, String id, String label) {
    return ChoiceChip(
      label: Text(label),
      selected: _prefs.scope == id,
      showCheckmark: false,
      onSelected: (_) => _setScope(id),
    );
  }

  Widget _sourcesPanel(ThemeData t, List<Source> sources, Set<String> selected) {
    final online = _prefs.scope == 'online';
    final selectedCount =
        sources.where((s) => selected.contains(s.key)).length;
    final allSelected =
        sources.isNotEmpty && selectedCount == sources.length;
    return Container(
      decoration: BoxDecoration(
        color: t.colorScheme.surfaceContainerHighest.withValues(alpha: .22),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => _sourcesOpen = !_sourcesOpen),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
              child: Row(
                children: [
                  const Icon(Icons.folder_outlined, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(online ? '在线搜索' : '聚合搜索',
                            style: t.textTheme.titleSmall),
                        const SizedBox(height: 2),
                        Text(
                          online ? '选择一个搜索源' : '搜索来源与选项',
                          style: t.textTheme.bodySmall?.copyWith(
                            color: t.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    _sourcesOpen ? Icons.expand_less : Icons.expand_more,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
          if (_sourcesOpen)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (sources.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6, top: 2),
                      child: Text(
                        _prefs.mediaType == 'comic'
                            ? '还没有启用的漫画源'
                            : _prefs.mediaType == 'novel'
                                ? '还没有启用的小说源'
                                : '还没有启用的搜索源',
                        style: t.textTheme.bodySmall?.copyWith(
                          color: t.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  else if (!online)
                    Row(
                      children: [
                        Text(
                          '已选 $selectedCount / ${sources.length}',
                          style: t.textTheme.bodySmall?.copyWith(
                            color: t.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: () =>
                              _setAllVisibleSources(sources, !allSelected),
                          icon: Icon(
                            allSelected ? Icons.deselect : Icons.select_all,
                            size: 18,
                          ),
                          label: Text(allSelected ? '取消全选' : '全选'),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            minimumSize: const Size(0, 32),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                      ],
                    ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final s in sources)
                        FilterChip(
                          avatar: Icon(
                            s.type == MediaType.comic
                                ? Icons.photo_library_outlined
                                : Icons.menu_book_outlined,
                            size: 15,
                          ),
                          label: Text(s.name),
                          selected: selected.contains(s.key),
                          showCheckmark: false,
                          onSelected: (_) => _onSourceTap(s),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _openManageSources,
                      icon: const Icon(Icons.tune, size: 18),
                      label: const Text('管理搜索源'),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildResults(ThemeData t) {
    if (_loading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(40),
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }

    final children = <Widget>[];

    if (_failures.isNotEmpty) {
      children.add(Container(
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 10),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: BoxDecoration(
          color: t.colorScheme.errorContainer.withValues(alpha: .28),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () => setState(() => _failuresOpen = !_failuresOpen),
              child: Row(
                children: [
                  Icon(Icons.error_outline,
                      size: 16, color: t.colorScheme.error),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${_failures.length} 个源失败',
                      style: t.textTheme.bodySmall
                          ?.copyWith(color: t.colorScheme.error),
                    ),
                  ),
                  Icon(
                    _failuresOpen ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                    color: t.colorScheme.error,
                  ),
                ],
              ),
            ),
            if (_failuresOpen) ...[
              for (final f in _failures)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '${f.source.name}：${f.message}',
                    style: t.textTheme.bodySmall
                        ?.copyWith(color: t.colorScheme.error),
                  ),
                ),
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _disableFailedSources,
                  icon: const Icon(Icons.block, size: 16),
                  label: Text('禁用这 ${_failures.length} 个失败源并重试'),
                  style: TextButton.styleFrom(
                    foregroundColor: t.colorScheme.error,
                  ),
                ),
              ),
            ],
          ],
        ),
      ));
    }

    if (_isLibrary) {
      if (_shelf.isEmpty) {
        children.add(_emptyHint(t, '我的书库里没有找到「$_keyword」'));
      } else {
        children.add(_groupHeader(t, '我的书库', _shelf.length, '__library__'));
        if (!_collapsed.contains('__library__')) {
          children.add(_coverGrid([
            for (final s in _shelf)
              SearchItem(
                sourceKey: s.sourceKey,
                id: s.id,
                title: s.title,
                cover: s.cover,
              ),
          ]));
        }
      }
    } else {
      if (_noSources) {
        children.add(_emptyHint(
          t,
          _prefs.mediaType == 'comic'
              ? '没有可搜索的漫画源，去「管理搜索源」勾选'
              : _prefs.mediaType == 'novel'
                  ? '没有可搜索的小说源，去「管理搜索源」勾选'
                  : '没有可搜索的源，去「管理搜索源」勾选',
        ));
      }
      if (_groups.isEmpty && _failures.isEmpty) {
        children.add(_emptyHint(t, '没有结果'));
      }
      for (final g in _groups) {
        final key = g.source.key;
        children.add(_sourceGroupHeader(t, g));
        if (!_collapsed.contains(key)) {
          children.add(_previewRow(t, g));
        }
      }
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: children,
    );
  }

  Widget _groupHeader(ThemeData t, String title, int count, String key) {
    final collapsed = _collapsed.contains(key);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          setState(() {
            if (!_collapsed.remove(key)) _collapsed.add(key);
          });
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Text(
                title,
                style: t.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(width: 8),
              Text(
                '$count',
                style: t.textTheme.bodySmall
                    ?.copyWith(color: t.colorScheme.onSurfaceVariant),
              ),
              const Spacer(),
              Icon(
                collapsed ? Icons.expand_more : Icons.expand_less,
                size: 20,
                color: t.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sourceGroupHeader(ThemeData t, _SourceGroup g) {
    final key = g.source.key;
    final collapsed = _collapsed.contains(key);
    final count =
        '${g.items.length}${g.maxPage != null && g.maxPage! > 1 ? '+' : ''}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => _openSourceSearch(g.source, _keyword),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        g.source.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      count,
                      style: t.textTheme.bodySmall
                          ?.copyWith(color: t.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: '在该站点搜索',
            icon: const Icon(Icons.search, size: 20),
            onPressed: () => _openSourceSearch(g.source, _keyword),
          ),
          IconButton(
            tooltip: collapsed ? '展开预览' : '折叠预览',
            icon: Icon(
              collapsed ? Icons.expand_more : Icons.expand_less,
              size: 20,
            ),
            onPressed: () {
              setState(() {
                if (!_collapsed.remove(key)) _collapsed.add(key);
              });
            },
          ),
        ],
      ),
    );
  }

  Widget _previewRow(ThemeData t, _SourceGroup g) {
    const limit = 12;
    final items = g.items.take(limit).toList();
    return SizedBox(
      height: 242,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
        itemCount: items.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, i) {
          if (i == items.length) {
            return SizedBox(
              width: 98,
              child: _OpenSourceCard(
                label: g.items.length > limit ? '查看全部' : '站内搜索',
                onTap: () => _openSourceSearch(g.source, _keyword),
              ),
            );
          }
          final it = items[i];
          return SizedBox(
            width: 108,
            child: SearchItemCard(
              item: it,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => DetailPage(
                    sourceKey: it.sourceKey,
                    workId: it.id,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _openSourceSearch(Source source, String keyword) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SourceSearchPage(
          sourceKey: source.key,
          initialKeyword: keyword,
        ),
      ),
    );
  }

  Widget _coverGrid(List<SearchItem> items) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: LayoutBuilder(
        builder: (context, c) {
          const gap = 10.0;
          final w = (c.maxWidth - gap * 3) / 4;
          return Wrap(
            spacing: gap,
            runSpacing: 16,
            children: [
              for (final it in items)
                SizedBox(
                  width: w,
                  child: SearchItemCard(
                    item: it,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => DetailPage(
                          sourceKey: it.sourceKey,
                          workId: it.id,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _emptyHint(ThemeData t, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 24),
        child: Center(
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: t.textTheme.bodyMedium
                ?.copyWith(color: t.colorScheme.onSurfaceVariant),
          ),
        ),
      );
}

class _OpenSourceCard extends StatelessWidget {
  const _OpenSourceCard({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        decoration: BoxDecoration(
          color: t.colorScheme.surfaceContainerHighest.withValues(alpha: .35),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: t.colorScheme.outlineVariant.withValues(alpha: .45),
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.search, size: 26, color: t.colorScheme.primary),
            const SizedBox(height: 8),
            Text(
              label,
              style: t.textTheme.labelMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
