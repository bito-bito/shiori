import 'package:flutter/material.dart';

import '../../ai/ai_models.dart';
import '../../ai/ai_service.dart';
import '../../ai/ai_settings_store.dart';

/// AI 书架整理面板：自然语言 → 筛选/收藏计划 → 预览 → 应用。
class AiShelfSheet extends StatefulWidget {
  const AiShelfSheet({super.key, required this.shelfSummary});

  final Map<String, int> shelfSummary;

  @override
  State<AiShelfSheet> createState() => _AiShelfSheetState();
}

class _AiShelfSheetState extends State<AiShelfSheet> {
  final _controller = TextEditingController();
  bool _loading = false;
  String? _error;
  AiShelfPlan? _plan;

  static const _examples = [
    '把未读的轻小说都收藏',
    '显示已收藏的漫画',
    '显示本地导入的书',
  ];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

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
      final plan = await AiSearchService().planShelf(
        config: AiSettingsStore.instance.config,
        userQuery: query,
        shelfSummary: widget.shelfSummary,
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

  String _mediaLabel(String value) => switch (value) {
        'comic' => '漫画',
        'novel' => '轻小说',
        _ => '全部',
      };

  String _actionLabel(String value) => switch (value) {
        'favorite' => '批量收藏',
        'unfavorite' => '批量取消收藏',
        _ => '只筛选，不改收藏',
      };

  List<String> _filterTags(AiShelfPlan plan) {
    final tags = <String>['内容：${_mediaLabel(plan.mediaType)}'];
    if (plan.favorite != null) {
      tags.add(plan.favorite! ? '已收藏' : '未收藏');
    }
    if (plan.read != null) tags.add(plan.read! ? '已读' : '未读');
    if (plan.local != null) tags.add(plan.local! ? '本地导入' : '在线');
    if (plan.keyword.trim().isNotEmpty) {
      tags.add('关键词：${plan.keyword.trim()}');
    }
    if (tags.length == 1) tags.add('不额外筛选');
    return tags;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final media = MediaQuery.of(context);
    final plan = _plan;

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
                      'AI 整理书架',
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
                '用一句话筛选书架，或批量收藏/取消收藏。',
                style: t.textTheme.bodySmall
                    ?.copyWith(color: t.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 14),
              if (plan == null) ...[
                TextField(
                  controller: _controller,
                  autofocus: true,
                  minLines: 2,
                  maxLines: 3,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                  decoration: InputDecoration(
                    hintText: '例如：把未读的轻小说都收藏',
                    filled: true,
                    fillColor: t
                        .colorScheme.surfaceContainerHighest
                        .withValues(alpha: .35),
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
                        '书架操作计划',
                        style: t.textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final tag in _filterTags(plan)) _tag(t, tag),
                          _tag(t, '操作：${_actionLabel(plan.action)}'),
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
                      if (!plan.hasFilter && plan.action == 'none') ...[
                        const SizedBox(height: 8),
                        Text(
                          '没有识别到具体条件，请返回重新描述。',
                          style: t.textTheme.bodySmall
                              ?.copyWith(color: t.colorScheme.error),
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
                      onPressed: !plan.hasFilter && plan.action == 'none'
                          ? null
                          : () => Navigator.of(context).pop(plan),
                      icon: const Icon(Icons.check, size: 18),
                      label: const Text('应用这个计划'),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              Text(
                'AI 只生成筛选和收藏计划，不会删除书架条目。批量收藏前还会让你确认数量。',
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
