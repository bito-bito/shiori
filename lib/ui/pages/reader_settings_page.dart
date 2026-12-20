import 'package:flutter/material.dart';

import '../../kira/models/novel_reader_settings.dart';
import '../../kira/pages/novel_reader/novel_reader_settings_sheet.dart';
import '../../store/stores.dart';

/// 小说「阅读中」设置页：把 Kira 的排版面板包成整页，风格对齐 Venera 的阅读设置。
class NovelReaderSettingsPage extends StatefulWidget {
  const NovelReaderSettingsPage({super.key, required this.initial});

  final NovelReaderSettings initial;

  @override
  State<NovelReaderSettingsPage> createState() => _NovelReaderSettingsPageState();
}

class _NovelReaderSettingsPageState extends State<NovelReaderSettingsPage> {
  late NovelReaderSettings _settings;

  @override
  void initState() {
    super.initState();
    _settings = widget.initial;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('阅读中')),
      body: NovelReaderSettingsSheet(
        settings: _settings,
        systemBrightness: MediaQuery.platformBrightnessOf(context),
        onChanged: (s) {
          setState(() => _settings = s);
          s.save();
        },
      ),
    );
  }
}

/// 漫画「阅读中」设置页（对应 Venera 的阅读设置面板里我们已实现的项）。
class ComicReaderSettingsPage extends StatefulWidget {
  const ComicReaderSettingsPage({super.key});

  @override
  State<ComicReaderSettingsPage> createState() => _ComicReaderSettingsPageState();
}

class _ComicReaderSettingsPageState extends State<ComicReaderSettingsPage> {
  ReaderPrefsStore get _prefs => ReaderPrefsStore.instance;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final p = _prefs;
    return Scaffold(
      appBar: AppBar(title: const Text('阅读中')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
            child: Row(
              children: [
                Text('阅读器',
                    style: t.textTheme.bodyMedium
                        ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                const SizedBox(width: 22),
                Text('经典阅读器', style: t.textTheme.bodyMedium),
                const SizedBox(width: 4),
                const Icon(Icons.expand_more, size: 18),
                const Spacer(),
                Text('全局默认',
                    style: t.textTheme.bodySmall
                        ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
          Divider(height: 1, color: t.colorScheme.outlineVariant.withValues(alpha: .4)),
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            title: const Text('点击翻页'),
            subtitle: const Text('分页模式下点击屏幕左右两侧翻页'),
            value: p.clickTurn,
            onChanged: (v) {
              p.setClickTurn(v);
              setState(() {});
            },
          ),
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            title: const Text('页面动画'),
            subtitle: const Text('翻页时的过渡动画'),
            value: p.pageAnimation,
            onChanged: (v) {
              p.setPageAnimation(v);
              setState(() {});
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('阅读模式', style: t.textTheme.titleMedium),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'continuous', label: Text('连续')),
                      ButtonSegment(value: 'paged', label: Text('分页')),
                    ],
                    selected: {p.comicMode},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) {
                      p.setComicMode(s.first);
                      setState(() {});
                    },
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  p.comicMode == 'paged' ? '分页（左右翻页）' : '连续（从上到下）',
                  style: t.textTheme.bodySmall
                      ?.copyWith(color: t.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Row(
              children: [
                Text('每侧边距（%）', style: t.textTheme.titleMedium),
                const Spacer(),
                Text('${p.marginPct.round()}',
                    style: t.textTheme.bodyMedium
                        ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
          Slider(
            value: p.marginPct,
            min: 0,
            max: 20,
            divisions: 20,
            onChanged: (v) {
              p.setMarginPct(v);
              setState(() {});
            },
          ),
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            title: const Text('阅读器夜间减光'),
            subtitle: const Text('压暗漫画画面，不改变系统亮度'),
            value: p.nightDim,
            onChanged: (v) {
              p.setNightDim(v);
              setState(() {});
            },
          ),
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            title: const Text('显示系统状态栏'),
            subtitle: const Text('关闭后进入沉浸式阅读'),
            value: p.showStatusBar,
            onChanged: (v) {
              p.setShowStatusBar(v);
              setState(() {});
            },
          ),
        ],
      ),
    );
  }
}
