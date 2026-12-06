import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/source.dart';
import '../../sources/registry.dart';
import '../../sources/repo.dart';
import '../../store/stores.dart';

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
    final merged = Listenable.merge([SourceRegistry.instance, SourceRepos.instance]);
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
                  ],
                ),
                if (repos.error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(repos.error!, style: t.textTheme.bodySmall?.copyWith(
                      color: t.colorScheme.error)),
                  ),
                _sectionTitle(t, '内置源'),
                for (final s in Sources.all) _builtinTile(t, s),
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
                Text('v${s.version} · 脚本已缓存，等待 JS 引擎',
                    style: t.textTheme.bodySmall?.copyWith(
                      color: t.colorScheme.onSurfaceVariant)),
              ],
            ),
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
                        onPressed: () => repo.install(s),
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
