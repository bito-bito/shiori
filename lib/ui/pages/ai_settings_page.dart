import 'package:flutter/material.dart';

import '../../ai/ai_models.dart';
import '../../ai/ai_service.dart';
import '../../ai/ai_settings_store.dart';

/// DeepSeek 接入设置：Key / 地址 / 模型 / 启用开关 / 连通性测试。
class AiSettingsPage extends StatefulWidget {
  const AiSettingsPage({super.key});

  @override
  State<AiSettingsPage> createState() => _AiSettingsPageState();
}

class _AiSettingsPageState extends State<AiSettingsPage> {
  late final TextEditingController _keyController;
  late final TextEditingController _baseController;
  late final TextEditingController _modelController;
  bool _enabled = true;
  bool _rerankEnabled = true;
  bool _obscureKey = true;
  bool _busy = false;
  String? _status;
  bool _statusIsError = false;

  AiSettingsStore get _store => AiSettingsStore.instance;

  @override
  void initState() {
    super.initState();
    _keyController = TextEditingController();
    _baseController = TextEditingController(text: _store.baseUrl);
    _modelController = TextEditingController(text: _store.model);
    _enabled = _store.enabled;
    _rerankEnabled = _store.rerankEnabled;
  }

  @override
  void dispose() {
    _keyController.dispose();
    _baseController.dispose();
    _modelController.dispose();
    super.dispose();
  }

  String get _effectiveKey {
    final typed = _keyController.text.trim();
    return typed.isEmpty ? _store.apiKey : typed;
  }

  AiConfig _currentConfig() {
    final base = _baseController.text.trim().isEmpty
        ? 'https://api.deepseek.com'
        : _baseController.text.trim();
    final model = _modelController.text.trim().isEmpty
        ? 'deepseek-chat'
        : _modelController.text.trim();
    return AiConfig(
      apiKey: _effectiveKey,
      baseUrl: base,
      model: model,
    );
  }

  Future<void> _save() async {
    if (_effectiveKey.isEmpty) {
      setState(() {
        _status = '请先填写 DeepSeek API Key';
        _statusIsError = true;
      });
      return;
    }
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      await _store.save(
        apiKey: _effectiveKey,
        baseUrl: _baseController.text,
        model: _modelController.text,
        enabled: _enabled,
        rerankEnabled: _rerankEnabled,
      );
      if (!mounted) return;
      _keyController.clear();
      setState(() {
        _busy = false;
        _status = '已保存';
        _statusIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = '保存失败：$e';
        _statusIsError = true;
      });
    }
  }

  Future<void> _test() async {
    final config = _currentConfig();
    if (config.apiKey.trim().isEmpty) {
      setState(() {
        _status = '请先填写 DeepSeek API Key';
        _statusIsError = true;
      });
      return;
    }
    setState(() {
      _busy = true;
      _status = '正在连接 DeepSeek…';
      _statusIsError = false;
    });
    try {
      await AiSearchService().testConnection(config: config);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = '连接成功';
        _statusIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = '$e';
        _statusIsError = true;
      });
    }
  }

  Future<void> _clearKey() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清除 DeepSeek Key？'),
        content: const Text('清除后会同时关闭 AI 助手。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _store.clearKey();
    if (!mounted) return;
    setState(() {
      _enabled = false;
      _keyController.clear();
      _status = '已清除 API Key';
      _statusIsError = false;
    });
  }

  InputDecoration _decoration(String label, {String? helper}) =>
      InputDecoration(
        labelText: label,
        helperText: helper,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final hasSavedKey = _store.hasKey;
    return Scaffold(
      appBar: AppBar(title: const Text('AI 设置')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 30),
        children: [
          Text(
            'DeepSeek 助手',
            style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            'AI 可以规划搜索、整理书架和分析失败源；真正的搜索、筛选和收藏仍由本地执行。',
            style: t.textTheme.bodySmall
                ?.copyWith(color: t.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _keyController,
            obscureText: _obscureKey,
            autocorrect: false,
            enableSuggestions: false,
            decoration: _decoration(
              'DeepSeek API Key',
              helper: hasSavedKey
                  ? '已有保存的 Key；留空保持不变'
                  : 'sk-...，只保存在本机 App 数据目录',
            ).copyWith(
              suffixIcon: IconButton(
                tooltip: _obscureKey ? '显示 Key' : '隐藏 Key',
                icon: Icon(
                  _obscureKey ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                ),
                onPressed: () => setState(() => _obscureKey = !_obscureKey),
              ),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _modelController,
            autocorrect: false,
            decoration: _decoration(
              '模型',
              helper: '默认 deepseek-chat；也可填 DeepSeek 控制台里的其它模型名',
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _baseController,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: _decoration(
              'API 地址',
              helper: '默认 https://api.deepseek.com；一般不用改',
            ),
          ),
          const SizedBox(height: 10),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _enabled,
            onChanged: (v) => setState(() => _enabled = v),
            title: const Text('启用 AI 助手'),
            subtitle: const Text('关闭后搜索、书架整理和失败分析里的 AI 入口会提示去开启'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _rerankEnabled,
            onChanged: (v) => setState(() => _rerankEnabled = v),
            title: const Text('AI 重排搜索结果'),
            subtitle: const Text('AI 搜索完成后，在每个源内按匹配度调整结果顺序（多一次接口调用）'),
          ),
          const SizedBox(height: 6),
          Text(
            'AI 重排只影响 AI 搜索返回的结果；普通搜索仍按源自己的顺序展示。',
            style: t.textTheme.bodySmall?.copyWith(
              color: t.colorScheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
          if (_status != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                _status!,
                style: t.textTheme.bodySmall?.copyWith(
                  color: _statusIsError
                      ? t.colorScheme.error
                      : t.colorScheme.primary,
                ),
              ),
            ),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _test,
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.wifi_tethering_outlined, size: 18),
                  label: const Text('测试连接'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy ? null : _save,
                  icon: const Icon(Icons.save_outlined, size: 18),
                  label: const Text('保存'),
                ),
              ),
            ],
          ),
          if (hasSavedKey)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _busy ? null : _clearKey,
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('清除已保存的 Key'),
              ),
            ),
          const SizedBox(height: 14),
          Text(
            '请求会发送：你输入的自然语言、已启用源的名称/类型/key、当前筛选选项；AI 重排时的候选标题/作者/标签/简介；整理书架时的书架数量统计；分析失败源时的失败源名称和错误信息。不会发送 Cookie、源脚本、漫画图片或书库正文。API 调用费用由你的 DeepSeek 账号承担。',
            style: t.textTheme.bodySmall?.copyWith(
              color: t.colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'DeepSeek 接口暂不可用时，搜索页会提示错误并允许按原文关键词回退搜索；AI 重排失败则保留源原顺序。',
            style: t.textTheme.bodySmall?.copyWith(
              color: t.colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}
