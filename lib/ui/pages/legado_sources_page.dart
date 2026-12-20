import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../legado/cookies.dart';
import '../../legado/presets.dart';
import '../../legado/store.dart';
import '../../sources/registry.dart';
import '../../store/stores.dart';

/// Legado 书源管理页：导入 / 启用停用 / 删除。
class LegadoSourcesPage extends StatefulWidget {
  const LegadoSourcesPage({super.key});

  @override
  State<LegadoSourcesPage> createState() => _LegadoSourcesPageState();
}

class _LegadoSourcesPageState extends State<LegadoSourcesPage> {
  LegadoSourceStore get _store => LegadoSourceStore.instance;

  Future<void> _openImport() async {
    final r = await Navigator.of(context).push<LegadoImportResult>(
      MaterialPageRoute(builder: (_) => const LegadoImportPage()),
    );
    if (!mounted) return;
    if (r == null) return;
    Sources.reloadLegado();
    final prefs = SearchPrefsStore.instance;
    final ids = {
      ...prefs.selectedSources,
      ...r.addedIds,
      ...r.updatedIds,
    };
    await prefs.setSelectedSources(ids);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('新增 ${r.added} 个，更新 ${r.updated} 个'
          '${r.skipped > 0 ? '，跳过 ${r.skipped} 个' : ''}'),
    ));
  }

  Future<void> _delete(LegadoRecord rec) async {
    final name = rec.source.bookSourceName.isEmpty
        ? rec.source.bookSourceUrl
        : rec.source.bookSourceName;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除书源？'),
        content: Text('「$name」将从列表里移除，书架上的书不受影响。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('删除')),
        ],
      ),
    );
    if (ok != true) return;
    await _store.remove(rec.id);
    final prefs = SearchPrefsStore.instance;
    if (prefs.selectedSources.contains(rec.id)) {
      final next = {...prefs.selectedSources}..remove(rec.id);
      await prefs.setSelectedSources(next);
    }
    // 清掉「管理搜索源」里遗留的禁用记录，避免以后重新导入同一个源时仍是关闭的
    if (!SourceRegistry.instance.isEnabled(rec.id)) {
      await SourceRegistry.instance.setEnabled(rec.id, true);
    }
    Sources.reloadLegado();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final merged = Listenable.merge([_store, SourceRegistry.instance]);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Legado 书源'),
        actions: [
          IconButton(
            tooltip: '导入书源',
            icon: const Icon(Icons.add),
            onPressed: _openImport,
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: merged,
        builder: (context, _) {
          final recs = _store.items;
          return ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
                child: Text(
                  '支持阅读 3.0 的 bookSource JSON（单个或数组）。'
                  '依赖 Java 高级接口 / 同步网络 / webView 的书源可能无法使用。',
                  style: t.textTheme.bodySmall
                      ?.copyWith(color: t.colorScheme.onSurfaceVariant),
                ),
              ),
              if (recs.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
                  child: Center(
                    child: Text(
                      '还没导入任何书源。点右上角 + 从网址或粘贴 JSON 导入。',
                      textAlign: TextAlign.center,
                      style: t.textTheme.bodyMedium
                          ?.copyWith(color: t.colorScheme.onSurfaceVariant),
                    ),
                  ),
                )
              else
                for (final rec in recs) _tile(t, rec),
            ],
          );
        },
      ),
    );
  }

  Widget _tile(ThemeData t, LegadoRecord rec) {
    final s = rec.source;
    final name = s.bookSourceName.isEmpty ? s.bookSourceUrl : s.bookSourceName;
    final group = s.bookSourceGroup.trim();
    final sub = [
      if (group.isNotEmpty) group,
      if (s.bookSourceUrl.isNotEmpty) s.bookSourceUrl,
      if (LegadoCookieStore.instance.hasManualCookie(s.bookSourceUrl))
        '已设 Cookie',
    ].join(' · ');
    return ListTile(
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        sub,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: t.textTheme.bodySmall
            ?.copyWith(color: t.colorScheme.onSurfaceVariant),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Switch(
            value: SourceRegistry.instance.isEnabled(rec.id),
            onChanged: (v) async {
              await SourceRegistry.instance.setEnabled(rec.id, v);
              if (mounted) setState(() {});
            },
          ),
          PopupMenuButton<String>(
            tooltip: '更多',
            icon: const Icon(Icons.more_vert, size: 20),
            onSelected: (v) {
              if (v == 'cookie') {
                _cookieDialog(rec);
              } else if (v == 'clear') {
                LegadoCookieStore.instance
                    .clearManualCookie(rec.source.bookSourceUrl);
                if (mounted) setState(() {});
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('已清除该源的手动 Cookie')),
                );
              } else if (v == 'delete') {
                _delete(rec);
              }
            },
            itemBuilder: (ctx) => [
              const PopupMenuItem(value: 'cookie', child: Text('设置 Cookie')),
              if (LegadoCookieStore.instance
                  .hasManualCookie(rec.source.bookSourceUrl))
                const PopupMenuItem(value: 'clear', child: Text('清除 Cookie')),
              const PopupMenuItem(value: 'delete', child: Text('删除书源')),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _cookieDialog(LegadoRecord rec) async {
    final t = Theme.of(context);
    final loginUrl = (rec.raw['loginUrl'] ?? '').toString().trim();
    final current =
        LegadoCookieStore.instance.manualCookie(rec.source.bookSourceUrl);
    final ctrl = TextEditingController(text: current);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('设置 Cookie'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '只对「${rec.source.bookSourceName.isEmpty ? rec.source.bookSourceUrl : rec.source.bookSourceName}」生效。'
                  '登录后把浏览器里的 Cookie 请求头整段贴过来，例如 a=b; c=d',
                  style: t.textTheme.bodySmall
                      ?.copyWith(color: t.colorScheme.onSurfaceVariant),
                ),
                if (loginUrl.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          loginUrl,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.textTheme.bodySmall,
                        ),
                      ),
                      IconButton(
                        tooltip: '复制登录地址',
                        icon: const Icon(Icons.copy, size: 16),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: loginUrl));
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(content: Text('登录地址已复制')),
                          );
                        },
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: ctrl,
                  maxLines: 6,
                  minLines: 3,
                  decoration: const InputDecoration(
                    hintText: 'a=b; c=d',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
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
    );
    if (saved == true) {
      await LegadoCookieStore.instance
          .setManualCookie(rec.source.bookSourceUrl, ctrl.text);
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cookie 已保存')),
        );
      }
    }
    ctrl.dispose();
  }
}

/// 导入 Legado 书源：网址或粘贴 JSON。
class LegadoImportPage extends StatefulWidget {
  const LegadoImportPage({super.key});

  @override
  State<LegadoImportPage> createState() => _LegadoImportPageState();
}

class _LegadoImportPageState extends State<LegadoImportPage> {
  final _url = TextEditingController();
  final _text = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _progress;

  @override
  void dispose() {
    _url.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _importVirtualTowel() async {
    await _run(
      () => LegadoSourceStore.instance.importUrls(
        kVirtualTowelLightNovelUrls,
        onProgress: (done, total) {
          if (mounted) {
            setState(() => _progress = '正在导入吉的书源集 $done/$total…');
          }
        },
      ),
    );
  }

  Future<void> _run(Future<LegadoImportResult> Function() action) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _progress = null;
    });
    try {
      final r = await action();
      if (!mounted) return;
      if (r.added == 0 && r.updated == 0) {
        setState(() {
          _busy = false;
          _progress = null;
          _error = '没有解析到可用书源（跳过 ${r.skipped} 个）';
        });
        return;
      }
      Navigator.of(context).pop(r);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progress = null;
        _error = '导入失败：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('导入书源')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text('从网址导入', style: t.textTheme.titleSmall),
          const SizedBox(height: 8),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'https://…/All_bookSource.json',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: (_busy || _url.text.trim().isEmpty)
                  ? null
                  : () => _run(() =>
                      LegadoSourceStore.instance.importUrl(_url.text.trim())),
              icon: const Icon(Icons.link, size: 18),
              label: const Text('从网址导入'),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ActionChip(
                label: const Text('ZWolken 轻小说合集'),
                onPressed: _busy
                    ? null
                    : () {
                        _url.text = kZwolkenLightNovelAll;
                        setState(() {});
                      },
              ),
              ActionChip(
                label: const Text('吉的书源集 · 哔哩轻小说'),
                onPressed: _busy
                    ? null
                    : () {
                        _url.text = kVirtualTowelBilinovel;
                        setState(() {});
                      },
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.tonalIcon(
                onPressed: _busy ? null : _importVirtualTowel,
                icon: const Icon(Icons.library_add_outlined, size: 18),
                label: const Text('一键导入吉的书源集（轻小说 9 个）'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '吉的书源集包含：轻之文库轻小说、三七轻小说、哔哩轻小说（含台湾站）、'
            'ESJ Zone、轻小说机翻、lk轻之国度、真白萌、轻小说文库、rezero。'
            '其中不少站点需要登录或本身访问受限，失败后可在搜索页一键禁用失败源。',
            style: t.textTheme.bodySmall
                ?.copyWith(color: t.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 22),
          Text('或者粘贴书源 JSON', style: t.textTheme.titleSmall),
          const SizedBox(height: 8),
          TextField(
            controller: _text,
            maxLines: 8,
            minLines: 5,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: '把阅读 3.0 导出的书源 JSON 粘贴到这里（单个或数组）',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: (_busy || _text.text.trim().isEmpty)
                  ? null
                  : () => _run(
                      () => LegadoSourceStore.instance.importText(_text.text)),
              icon: const Icon(Icons.file_download_outlined, size: 18),
              label: const Text('解析并导入'),
            ),
          ),
          if (_busy) ...[
            const SizedBox(height: 18),
            const LinearProgressIndicator(),
            if (_progress != null) ...[
              const SizedBox(height: 6),
              Text(
                _progress!,
                style: t.textTheme.bodySmall
                    ?.copyWith(color: t.colorScheme.onSurfaceVariant),
              ),
            ],
          ],
          if (_error != null) ...[
            const SizedBox(height: 14),
            Text(_error!,
                style: t.textTheme.bodySmall
                    ?.copyWith(color: t.colorScheme.error)),
          ],
          const SizedBox(height: 22),
          Text(
            '说明：JSON 支持单个书源对象、书源数组，以及 {"data": [...]} 形式的合集。'
            '导入成功后可在搜索页的「管理搜索源」里勾选。',
            style: t.textTheme.bodySmall
                ?.copyWith(color: t.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
