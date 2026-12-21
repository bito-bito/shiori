import 'package:flutter/material.dart';

import '../../ai/ai_models.dart';
import '../../ai/ai_service.dart';
import '../../ai/ai_settings_store.dart';
import '../../core/source.dart';

/// AI 搜索面板：输入自然语言 → DeepSeek 规划 → 预览 → 返回可执行计划。
class AiSearchSheet extends StatefulWidget {
  const AiSearchSheet({
    super.key,
    required this.sources,
    required this.currentMediaType,
    required this.currentSourceKeys,
  });

  final List<Source> sources;
  final String currentMediaType;
  final Set<String> currentSourceKeys;

  @override
  State<AiSearchSheet> createState() => _AiSearchSheetState();
}

class _AiSearchSheetState extends State<AiSearchSheet> {
  final _controller = TextEditingController();
  bool _loading = false;
  String? _error;
  AiSearchPlan? _plan;

  static const _examples = [
    '找几部男主复仇的漫画',
    '碧蓝档案同人，优先禁漫',
    '校园恋爱轻小说',
    '按总排行找热门漫画',
  ];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  List<AiSourceInfo> get _sourceInfos => [
        for (final source in widget.sources)
          AiSourceInfo(
            key: source.key,
            name: source.name,
            type: source.type.name,
          ),
      ];

  Future<void> _submit() async {
    final query = _controller.text.trim();
    if (query.isEmpty || _loading) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
      _plan = null;
    });
    try {
      final plan = await AiSearchService().planSearch(
        config: AiSettingsStore.instance.config,
        userQuery: query,
        currentMediaType: widget.currentMediaType,
        currentSourceKeys: widget.currentSourceKeys,
        sources: _sourceInfos,
      );
      if (!mounted) return;
      setState(() {
        _loading = false;
        _plan = plan;
      });
    } on AiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'DeepSeek 请求失败：$e';
      });
    }
  }

  String _mediaLabel(String value) {
    switch (value) {
      case 'comic':
        return '漫画';
      case 'novel':
        return '轻小说';
      default:
        return '全部';
    }
  }

  List<String> _sourceNames(AiSearchPlan plan) {
    final known = {for (final source in widget.sources) source.key: source.name};
    return [
      for (final key in plan.sourceKeys)
        if (known.containsKey(key)) known[key]!,
    ];
  }

  List<String> _preferredNames(AiSearchPlan plan) {
    final known = {for (final source in widget.sources) source.key: source.name};
    return [
      for (final key in plan.preferredSourceKeys)
        if (known.containsKey(key)) known[key]!,
    ];
  }

  void _fallbackToRawQuery() {
    final query = _controller.text.trim();
    if (query.isEmpty) return;
    Navigator.of(context).pop(
      AiSearchPlan(
        keyword: query,
        mediaType: widget.currentMediaType,
        sourceKeys: const [],
        explanation: 'AI 暂不可用，按原文搜索。',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final media = MediaQuery.of(context);
    final plan = _plan;
    final sourceNames = plan == null ? const <String>[] : _sourceNames(plan);
    final preferredNames =
        plan == null ? const <String>[] : _preferredNames(plan);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.auto_awesome, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'AI 搜索',
                      style: t.textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              Text(
                '用一句话描述想找的作品，DeepSeek 会生成可确认的搜索计划。',
                style: t.textTheme.bodySmall
                    ?.copyWith(color: t.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 14),
              if (plan == null) ...[
                TextField(
                  controller: _controller,
                  autofocus: true,
                  minLines: 2,
                  maxLines: 4,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                  decoration: InputDecoration(
                    hintText: '例如：找几部男主复仇的漫画，优先禁漫',
                    filled: true,
                    fillColor:
                        t.colorScheme.surfaceContainerHighest.withValues(alpha: .35),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final example in _examples)
                      ActionChip(
                        label: Text(example),
                        onPressed: _loading
                            ? null
                            : () => setState(() => _controller.text = example),
                      ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: t.colorScheme.error.withValues(alpha: .08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _error!,
                      style: t.textTheme.bodySmall
                          ?.copyWith(color: t.colorScheme.error),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  children: [
                    if (_error != null)
                      TextButton(
                        onPressed: _loading ? null : _fallbackToRawQuery,
                        child: const Text('按原文搜索'),
                      ),
                    const Spacer(),
                    FilledButton.icon(
                      onPressed: _loading ? null : _submit,
                      icon: _loading
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.auto_awesome, size: 18),
                      label: Text(_loading ? '正在理解…' : '让 DeepSeek 规划'),
                    ),
                  ],
                ),
              ] else ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: t.colorScheme.surfaceContainerHighest
                        .withValues(alpha: .32),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        plan.keyword,
                        style: t.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          _tag(t, '内容：${_mediaLabel(plan.mediaType)}'),
                          if (plan.sortIntent != 'default')
                            _tag(t, '排序：${aiSortIntentLabel(plan.sortIntent)}'),
                          for (final name in sourceNames) _tag(t, '源：$name'),
                          if (sourceNames.isEmpty)
                            _tag(t, '源：沿用当前选择'),
                          for (final name in preferredNames)
                            _tag(t, '优先：$name'),
                        ],
                      ),
                      if (plan.explanation.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          plan.explanation,
                          style: t.textTheme.bodySmall?.copyWith(
                            color: t.colorScheme.onSurfaceVariant,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    TextButton(
                      onPressed: () => setState(() => _plan = null),
                      child: const Text('返回修改'),
                    ),
                    const Spacer(),
                    FilledButton.icon(
                      onPressed: () => Navigator.of(context).pop(plan),
                      icon: const Icon(Icons.search, size: 18),
                      label: const Text('使用这个计划搜索'),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              Text(
                '规划只发送你的描述和已启用源的名称/key；开启 AI 重排时，候选结果的标题/作者/标签/简介也会发送给 DeepSeek。不会发送 Cookie、源脚本、图片或本地正文。',
                style: t.textTheme.bodySmall?.copyWith(
                  color: t.colorScheme.onSurfaceVariant.withValues(alpha: .8),
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tag(ThemeData t, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: t.colorScheme.primary.withValues(alpha: .14),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          text,
          style: t.textTheme.labelSmall
              ?.copyWith(color: t.colorScheme.primary),
        ),
      );
}
