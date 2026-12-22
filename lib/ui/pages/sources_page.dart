import 'package:flutter/material.dart';

import '../../ai/ai_settings_store.dart';
import '../../core/models.dart';
import '../../core/net_config.dart';
import '../../core/source.dart';
import '../../legado/store.dart';
import '../../runtime/js_source.dart';
import '../../sources/legado_source.dart';
import '../../sources/registry.dart';
import '../../sources/repo.dart';
import '../../store/jm_domain_store.dart';
import '../../store/stores.dart';
import 'ai_settings_page.dart';
import 'legado_sources_page.dart';

class SourcesPage extends StatefulWidget {
  const SourcesPage({super.key});

  @override
  State<SourcesPage> createState() => _SourcesPageState();
}

class _SourcesPageState extends State<SourcesPage> {
  @override
  void initState() {
    super.initState();
    SourceRepos.instance.load();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final merged = Listenable.merge([
      SourceRegistry.instance,
      SourceRepos.instance,
      JmDomainStore.instance,
      LegadoSourceStore.instance,
      AiSettingsStore.instance,
    ]);
    return Scaffold(
      body: SafeArea(
        child: AnimatedBuilder(
          animation: merged,
          builder: (context, _) {
            final repos = SourceRepos.instance;
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
              children: [
                Row(
                  children: [
                    Text('源', style: t.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700, letterSpacing: 2)),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: _addRepoDialog,
                      icon: const Icon(Icons.add_link, size: 16),
                      label: const Text('仓库'),
                    ),
                    TextButton.icon(
                      onPressed: _pasteScriptDialog,
                      icon: const Icon(Icons.content_paste, size: 16),
                      label: const Text('粘贴'),
                    ),
                  ],
                ),
                if (repos.error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(repos.error!, style: t.textTheme.bodySmall?.copyWith(
                      color: t.colorScheme.error)),
                  ),
                _sectionTitle(t, '网络'),
                _networkTile(t),
                const SizedBox(height: 18),
                _sectionTitle(t, 'AI 助手'),
                _aiTile(t),
                const SizedBox(height: 18),
                _sectionTitle(t, 'Legado 书源'),
                _legadoTile(t),
                const SizedBox(height: 18),
                _sectionTitle(t, '内置源'),
                for (final s in Sources.all.where((s) =>
                    s.searchable && s is! JsSource && s is! LegadoSource))
                  _builtinTile(t, s),
                const SizedBox(height: 22),
                _sectionTitle(t, '自定义源'),
                if (repos.installed.isEmpty)
                  _hint(t, '还没有添加。展开下面的仓库，点「安装」。')
                else
                  for (final s in repos.installed) _installedTile(t, s),
                const SizedBox(height: 22),
                _sectionTitle(t, '源仓库'),
                if (repos.repos.isEmpty) _hint(t, '点右上角「仓库」添加一个 index.json 地址。'),
                for (final url in repos.repos) _repoCard(t, url),
                const SizedBox(height: 18),
                _note(t),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _sectionTitle(ThemeData t, String s) => Padding(
        padding: const EdgeInsets.only(bottom: 8, top: 2),
        child: Text(s, style: t.textTheme.titleSmall?.copyWith(
          color: t.colorScheme.primary)),
      );

  Widget _hint(ThemeData t, String s) => Padding(
        padding: const EdgeInsets.only(bottom: 10, left: 2),
        child: Text(s, style: t.textTheme.bodySmall?.copyWith(
          color: t.colorScheme.onSurfaceVariant)),
      );

  Widget _builtinTile(ThemeData t, Source s) {
    final enabled = SourceRegistry.instance.isEnabled(s.key);
    final isComic = s.type == MediaType.comic;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: t.colorScheme.surfaceContainerHighest.withValues(alpha: .26),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(isComic ? Icons.photo_library_outlined : Icons.menu_book_outlined,
              size: 18, color: t.colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.name, style: t.textTheme.titleSmall),
                Text('${isComic ? "漫画" : "轻小说"} · ${s.language}',
                    style: t.textTheme.bodySmall?.copyWith(
                      color: t.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
          Switch(
            value: enabled,
            onChanged: (v) => SourceRegistry.instance.setEnabled(s.key, v),
          ),
        ],
      ),
    );
  }

  Widget _installedTile(ThemeData t, RemoteSource s) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: t.colorScheme.surfaceContainerHighest.withValues(alpha: .26),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.extension_outlined, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.name, style: t.textTheme.titleSmall),
                FutureBuilder<int?>(
                  future: SourceRepos.instance.scriptSize(s.key),
                  builder: (context, snap) {
                    final size = snap.data;
                    final ok = size != null;
                    return Text(
                      'v${s.version} · ${ok ? "✓ 已缓存 ${(size / 1024).toStringAsFixed(1)} KB" : "⚠ 脚本缺失"}',
                      style: t.textTheme.bodySmall?.copyWith(
                        color: ok
                            ? t.colorScheme.onSurfaceVariant
                            : t.colorScheme.error,
                      ),
                    );
                  },
                ),
                if (s.key == 'jm')
                  Text(
                    JmDomainStore.instance.host == null
                        ? '禁漫线路：自动'
                        : '禁漫线路：自动 · ${JmDomainStore.instance.host}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.textTheme.bodySmall?.copyWith(
                      color: t.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          if (s.repoUrl.isNotEmpty)
            IconButton(
              tooltip: '重新下载',
              icon: const Icon(Icons.refresh, size: 18),
              onPressed: () async {
                final ok = await SourceRepos.instance.install(s);
                if (ok) Sources.loadInstalled();
              },
            ),
          IconButton(
            tooltip: '删除',
            icon: const Icon(Icons.delete_outline, size: 18),
            onPressed: () => SourceRepos.instance.uninstall(s.key),
          ),
        ],
      ),
    );
  }

  Widget _repoCard(ThemeData t, String url) {
    final repo = SourceRepos.instance;
    final list = repo.availableOf(url);
    final loading = repo.isLoading(url);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(
        color: t.colorScheme.surfaceContainerHighest.withValues(alpha: .18),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: t.colorScheme.outlineVariant.withValues(alpha: .25)),
      ),
      child: Theme(
        data: t.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(left: 4, right: 4, bottom: 8),
          leading: loading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.cloud_outlined, size: 18),
          title: Text(url, style: t.textTheme.bodySmall,
              maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('${list.length} 个源',
              style: t.textTheme.bodySmall?.copyWith(
                color: t.colorScheme.onSurfaceVariant)),
          trailing: IconButton(
            icon: const Icon(Icons.refresh, size: 18),
            onPressed: () => repo.refresh(url),
          ),
          children: [
            for (final s in list)
              ListTile(
                dense: true,
                contentPadding: const EdgeInsets.only(left: 8, right: 0),
                title: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                    'v${s.version}${s.description == null ? "" : " · ${s.description}"}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.textTheme.bodySmall?.copyWith(
                      color: t.colorScheme.onSurfaceVariant)),
                trailing: repo.isInstalled(s.key)
                    ? Icon(Icons.check_circle, size: 18, color: t.colorScheme.primary)
                    : TextButton(
                        onPressed: () async {
                          final ok = await repo.install(s);
                          if (ok) Sources.loadInstalled();
                        },
                        child: const Text('安装', style: TextStyle(fontSize: 12)),
                      ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _note(ThemeData t) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: t.colorScheme.surfaceContainerHighest.withValues(alpha: .14),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          '源仓库用的是 Venera 的 index.json 格式，可以直接填别人的仓库地址。'
          '脚本会下载到本地；执行需要 JS 引擎，正在接入（M2）。',
          style: t.textTheme.bodySmall?.copyWith(
            color: t.colorScheme.onSurfaceVariant, height: 1.6),
        ),
      );

  /// 粘贴导入：绕过网络，直接把一段 JS 存成源。
  Future<void> _pasteScriptDialog() async {
    final nameCtrl = TextEditingController();
    final scriptCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('粘贴脚本导入'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: '源名称',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: scriptCtrl,
                maxLines: 8,
                minLines: 4,
                decoration: const InputDecoration(
                  labelText: 'JS 源码（整段粘贴）',
                  border: OutlineInputBorder(),
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('导入')),
        ],
      ),
    );
    if (ok != true) return;
    final name = nameCtrl.text.trim().isEmpty ? '本地源' : nameCtrl.text.trim();
    final script = scriptCtrl.text;
    if (script.trim().isEmpty) return;
    final key = 'local_${name.hashCode.toUnsigned(32).toRadixString(16)}';
    final done = await SourceRepos.instance.importScript(key, name, script);
    if (done) Sources.loadInstalled();
  }

  Widget _aiTile(ThemeData t) {
    final ai = AiSettingsStore.instance;
    final subtitle = !ai.hasKey
        ? '未配置 · 点击填写 DeepSeek API Key'
        : ai.enabled
            ? '已启用 · ${ai.model}${ai.rerankEnabled ? ' · 重排开' : ' · 重排关'}'
            : '已关闭 · ${ai.model}';
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () async {
        await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const AiSettingsPage()),
        );
        if (mounted) setState(() {});
      },
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        decoration: BoxDecoration(
          color: t.colorScheme.surfaceContainerHighest.withValues(alpha: .26),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            const Icon(Icons.auto_awesome, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('DeepSeek 助手', style: t.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: t.textTheme.bodySmall?.copyWith(
                      color: t.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, size: 18),
          ],
        ),
      ),
    );
  }

  Widget _legadoTile(ThemeData t) {
    final store = LegadoSourceStore.instance;
    final total = store.items.length;
    final enabled = store.items
        .where((e) => SourceRegistry.instance.isEnabled(e.id))
        .length;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () async {
        await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const LegadoSourcesPage()),
        );
        Sources.reloadLegado();
        if (mounted) setState(() {});
      },
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        decoration: BoxDecoration(
          color: t.colorScheme.surfaceContainerHighest.withValues(alpha: .26),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            const Icon(Icons.auto_stories_outlined, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Legado 书源', style: t.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    total == 0
                        ? '未导入 · 支持阅读 3.0 的 bookSource JSON'
                        : '已导入 $total 个 · 搜索启用 $enabled 个',
                    style: t.textTheme.bodySmall?.copyWith(
                        color: t.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, size: 18),
          ],
        ),
      ),
    );
  }

  Widget _networkTile(ThemeData t) {
    final c = NetConfig.instance;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: _networkDialog,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        decoration: BoxDecoration(
          color: t.colorScheme.surfaceContainerHighest.withValues(alpha: .26),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            const Icon(Icons.wifi_tethering, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('代理与超时', style: t.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text('${c.summary} · 超时 ${c.timeoutSec}s · 改完重启生效',
                      style: t.textTheme.bodySmall?.copyWith(
                        color: t.colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, size: 18),
          ],
        ),
      ),
    );
  }

  Future<void> _networkDialog() async {
    final c = NetConfig.instance;
    final hostCtrl = TextEditingController(text: c.proxyHost);
    final portCtrl = TextEditingController(
        text: c.proxyPort > 0 ? '${c.proxyPort}' : '');
    final timeoutCtrl = TextEditingController(text: '${c.timeoutSec}');
    var manual = c.manualProxy;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: const Text('网络设置'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('手动代理'),
                  subtitle: const Text('关闭时直连（跟随环境变量）'),
                  value: manual,
                  onChanged: (v) => setSt(() => manual = v),
                ),
                TextField(
                  controller: hostCtrl,
                  enabled: manual,
                  decoration: const InputDecoration(
                    labelText: '代理主机',
                    hintText: '127.0.0.1',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: portCtrl,
                  enabled: manual,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '端口',
                    hintText: '7890',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: timeoutCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '超时（秒）',
                    hintText: '25',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('保存')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    c.manualProxy = manual;
    c.proxyHost = hostCtrl.text.trim();
    c.proxyPort = int.tryParse(portCtrl.text.trim()) ?? 0;
    c.timeoutSec = (int.tryParse(timeoutCtrl.text.trim()) ?? 25).clamp(5, 120).toInt();
    await c.save();
    if (mounted) setState(() {});
  }

  Future<void> _addRepoDialog() async {
    final ctrl = TextEditingController(
      text: 'https://git.nyne.dev/nyne/venera-configs/raw/branch/main/index.json',
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('添加源仓库'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 3,
          minLines: 1,
          decoration: const InputDecoration(
            hintText: 'index.json 的地址',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('添加')),
        ],
      ),
    );
    if (ok == true) await SourceRepos.instance.addRepo(ctrl.text);
  }
}
