import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models.dart';
import '../../kira/models/novel_reader_settings.dart';
import '../../kira/theme/novel_reader_theme.dart';
import '../../sources/registry.dart';
import '../../store/stores.dart';
import 'reader_settings_page.dart';

class ReaderPage extends StatefulWidget {
  const ReaderPage({
    super.key,
    required this.sourceKey,
    required this.detailId,
    required this.chapter,
  });

  final String sourceKey;
  final String detailId;
  final ChapterInfo chapter;

  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends State<ReaderPage> {
  ChapterContent? _content;
  String? _error;
  bool _loading = true;
  NovelReaderSettings _novelSettings = const NovelReaderSettings();
  final _comicPageController = PageController();
  int _comicPageCount = 0;

  @override
  void initState() {
    super.initState();
    _load();
    _loadNovelSettings();
    ReaderPrefsStore.instance.addListener(_onPrefsChanged);
    _applySystemUi();
  }

  @override
  void dispose() {
    ReaderPrefsStore.instance.removeListener(_onPrefsChanged);
    _comicPageController.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _onPrefsChanged() {
    _applySystemUi();
    if (mounted) setState(() {});
  }

  void _applySystemUi() {
    final show = ReaderPrefsStore.instance.showStatusBar;
    SystemChrome.setEnabledSystemUIMode(
      show ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky,
    );
  }

  Future<void> _loadNovelSettings() async {
    try {
      final s = await NovelReaderSettings.load();
      if (mounted) setState(() => _novelSettings = s);
    } catch (_) {
      // 首次运行或测试环境里 SharedPreferences 不可用，用默认值即可
    }
  }

  Future<void> _openNovelSettings() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => NovelReaderSettingsPage(initial: _novelSettings),
    ));
    try {
      final s = await NovelReaderSettings.load();
      if (mounted) setState(() => _novelSettings = s);
    } catch (_) {}
  }

  Future<void> _openComicSettings() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => const ComicReaderSettingsPage(),
    ));
  }

  Future<void> _load() async {
    final source = Sources.byKey(widget.sourceKey);
    if (source == null) {
      setState(() {
        _loading = false;
        _error = '源不存在';
      });
      return;
    }
    try {
      final c = await source.loadChapter(widget.detailId, widget.chapter.id);
      if (!mounted) return;
      setState(() {
        _content = c;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final isNovel = _content is NovelContent;
    final palette = isNovel
        ? NovelReaderPalette.resolve(
            _novelSettings, MediaQuery.platformBrightnessOf(context))
        : null;
    final prefs = ReaderPrefsStore.instance;

    Widget bodyContent = _loading
        ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
        : _error != null
            ? _errorView(base)
            : _buildContent(base, _content!);

    // 漫画夜间减光：在画面上盖一层半透明黑，不改系统亮度
    if (_content is ComicContent && prefs.nightDim) {
      bodyContent = Stack(
        children: [
          Positioned.fill(child: bodyContent),
          Positioned.fill(
            child: IgnorePointer(
              child: ColoredBox(color: Colors.black.withValues(alpha: .30)),
            ),
          ),
        ],
      );
    }

    Widget body = Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text(widget.chapter.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: base.textTheme.titleSmall),
        actions: [
          if (isNovel)
            IconButton(
              tooltip: '阅读设置',
              icon: const Icon(Icons.text_fields),
              onPressed: _openNovelSettings,
            )
          else
            IconButton(
              tooltip: '阅读设置',
              icon: const Icon(Icons.tune),
              onPressed: _openComicSettings,
            ),
          IconButton(
            tooltip: '返回目录',
            icon: const Icon(Icons.list),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      body: bodyContent,
    );

    if (palette != null) {
      body = Theme(
        data: palette
            .applyTo(base)
            .copyWith(scaffoldBackgroundColor: palette.background),
        child: body,
      );
    }
    return body;
  }

  Widget _errorView(ThemeData t) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off, size: 44, color: t.colorScheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(_error!,
                textAlign: TextAlign.center,
                style: t.textTheme.bodySmall
                    ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 16),
            OutlinedButton(
                onPressed: () {
                  setState(() {
                    _loading = true;
                    _error = null;
                  });
                  _load();
                },
                child: const Text('重试')),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(ThemeData t, ChapterContent content) {
    switch (content) {
      case ComicContent(:final pages):
        return _buildComic(t, pages);
      case NovelContent(:final blocks):
        return _NovelView(blocks: blocks, settings: _novelSettings);
    }
  }

  Widget _buildComic(ThemeData t, List<String> pages) {
    if (pages.isEmpty) {
      return const Center(child: Text('这一话没有图片'));
    }
    final prefs = ReaderPrefsStore.instance;
    _comicPageCount = pages.length;
    final width = MediaQuery.of(context).size.width;
    final margin = width * prefs.marginPct / 100;

    if (prefs.comicMode == 'paged') {
      return PageView.builder(
        controller: _comicPageController,
        itemCount: pages.length,
        itemBuilder: (context, i) {
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) {
              if (!prefs.clickTurn) return;
              final w = MediaQuery.of(context).size.width;
              if (d.localPosition.dx < w / 3) {
                _turnComic(-1);
              } else if (d.localPosition.dx > w * 2 / 3) {
                _turnComic(1);
              }
            },
            child: ColoredBox(
              color: Colors.black,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: margin),
                child: SizedBox.expand(
                  child: _ReaderImage(url: pages[i], index: i, contain: true),
                ),
              ),
            ),
          );
        },
      );
    }
    return ListView.builder(
      padding: EdgeInsets.zero,
      itemCount: pages.length,
      itemBuilder: (context, i) => Padding(
        padding: EdgeInsets.symmetric(horizontal: margin),
        child: _ReaderImage(url: pages[i], index: i),
      ),
    );
  }

  void _turnComic(int delta) {
    if (!_comicPageController.hasClients) return;
    final current =
        _comicPageController.page?.round() ?? _comicPageController.initialPage;
    final target = current + delta;
    if (target < 0 || (_comicPageCount > 0 && target >= _comicPageCount)) return;
    final animate = ReaderPrefsStore.instance.pageAnimation;
    _comicPageController.animateToPage(
      target,
      duration: animate ? const Duration(milliseconds: 260) : Duration.zero,
      curve: Curves.easeOut,
    );
  }
}

class _ReaderImage extends StatelessWidget {
  const _ReaderImage({
    required this.url,
    required this.index,
    this.contain = false,
  });

  final String url;
  final int index;
  final bool contain;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Stack(
      children: [
        Image.network(
          url,
          fit: contain ? BoxFit.contain : BoxFit.fitWidth,
          width: contain ? null : double.infinity,
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return AspectRatio(
              aspectRatio: 2 / 3,
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    value: progress.expectedTotalBytes == null
                        ? null
                        : progress.cumulativeBytesLoaded /
                            progress.expectedTotalBytes!,
                  ),
                ),
              ),
            );
          },
          errorBuilder: (_, __, ___) => Container(
            height: 240,
            color: t.colorScheme.surfaceContainerHighest,
            child: const Center(child: Text('图片加载失败')),
          ),
        ),
        Positioned(
          right: 10,
          top: 10,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: .55),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text('${index + 1}',
                style: const TextStyle(color: Colors.white70, fontSize: 11)),
          ),
        ),
      ],
    );
  }
}

/// 小说正文渲染：字号 / 行距 / 段距 / 正文宽度 / 主题 / 字体 / 隐藏空行
/// 都来自移植自 Kira 的 NovelReaderSettings。
class _NovelView extends StatelessWidget {
  const _NovelView({required this.blocks, required this.settings});

  final List<Block> blocks;
  final NovelReaderSettings settings;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final fg = t.colorScheme.onSurface;
    final visible = settings.ignoreBlankParagraphs
        ? blocks
            .where((b) => b.type == 'img' || (b.text ?? '').trim().isNotEmpty)
            .toList()
        : blocks;

    final textStyle = TextStyle(
      color: fg,
      fontSize: settings.fontSize,
      height: settings.lineHeight,
      fontFamily: settings.fontFamily.isEmpty ? null : settings.fontFamily,
    );

    return Container(
      color: t.scaffoldBackgroundColor,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: settings.contentWidth),
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 64),
            itemCount: visible.length,
            itemBuilder: (context, i) {
              final b = visible[i];
              switch (b.type) {
                case 'img':
                  return Padding(
                    padding: EdgeInsets.only(bottom: settings.paragraphSpacing),
                    child: Image.network(b.url ?? '',
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                  );
                case 'h':
                  return Padding(
                    padding: EdgeInsets.only(
                      top: settings.fontSize * 0.6,
                      bottom: settings.paragraphSpacing,
                    ),
                    child: Text(
                      b.text ?? '',
                      style: textStyle.copyWith(
                        fontSize: settings.fontSize + 4,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  );
                default:
                  return Padding(
                    padding: EdgeInsets.only(bottom: settings.paragraphSpacing),
                    child: Text(b.text ?? '', style: textStyle),
                  );
              }
            },
          ),
        ),
      ),
    );
  }
}
