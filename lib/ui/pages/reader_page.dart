import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models.dart';
import '../../kira/models/novel_reader_settings.dart';
import '../../kira/theme/novel_reader_theme.dart';
import '../../sources/registry.dart';
import '../../store/stores.dart';
import '../widgets/book_cover.dart';
import 'reader_settings_page.dart';

class ReaderPage extends StatefulWidget {
  const ReaderPage({
    super.key,
    required this.sourceKey,
    required this.detailId,
    required this.chapter,
    this.bookTitle,
    this.bookAuthor,
    this.bookCover,
    this.chapters = const <ChapterInfo>[],
  });

  final String sourceKey;
  final String detailId;
  final ChapterInfo chapter;
  final String? bookTitle;
  final String? bookAuthor;
  final String? bookCover;
  final List<ChapterInfo> chapters;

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
  late ChapterInfo _chapter;
  int _loadSeq = 0;
  bool _turning = false;

  @override
  void initState() {
    super.initState();
    _chapter = widget.chapter;
    _load();
    _loadNovelSettings();
    ReaderPrefsStore.instance.addListener(_onPrefsChanged);
    ShelfStore.instance.addListener(_onShelfChanged);
    _applySystemUi();
  }

  @override
  void dispose() {
    ReaderPrefsStore.instance.removeListener(_onPrefsChanged);
    ShelfStore.instance.removeListener(_onShelfChanged);
    _comicPageController.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _onPrefsChanged() {
    _applySystemUi();
    if (mounted) setState(() {});
  }

  void _onShelfChanged() {
    if (mounted) setState(() {});
  }

  int get _chapterIndex =>
      widget.chapters.indexWhere((c) => c.id == _chapter.id);

  ShelfItem? get _shelfItem {
    final uid = '${widget.sourceKey}::${widget.detailId}';
    for (final it in ShelfStore.instance.items) {
      if (it.uid == uid) return it;
    }
    return null;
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
    final seq = ++_loadSeq;
    final source = Sources.byKey(widget.sourceKey);
    if (source == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '源不存在';
        });
      }
      return;
    }
    try {
      final c = await source.loadChapter(widget.detailId, _chapter.id);
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _content = c;
        _loading = false;
        _error = null;
      });
      try {
        await _recordProgress();
      } catch (_) {}
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _recordProgress() async {
    final title = (widget.bookTitle ?? _chapter.title).trim();
    await HistoryStore.instance.record(HistoryItem(
      sourceKey: widget.sourceKey,
      id: widget.detailId,
      title: title.isEmpty ? _chapter.title : title,
      cover: widget.bookCover,
      chapterId: _chapter.id,
      chapterTitle: _chapter.title,
    ));
    final uid = '${widget.sourceKey}::${widget.detailId}';
    if (ShelfStore.instance.contains(uid)) {
      await ShelfStore.instance.setLastChapter(uid, _chapter.title);
    }
  }

  Future<void> _toggleBookmark() async {
    final uid = '${widget.sourceKey}::${widget.detailId}';
    final shelf = ShelfStore.instance;
    final existing = _shelfItem;
    if (existing == null) {
      await shelf.add(ShelfItem(
        sourceKey: widget.sourceKey,
        id: widget.detailId,
        title: widget.bookTitle ?? _chapter.title,
        cover: widget.bookCover,
        author: widget.bookAuthor,
        lastChapter: _chapter.title,
      ));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('已加入书架'),
            duration: Duration(seconds: 1),
          ),
        );
      }
    } else {
      await shelf.toggleFavorite(uid);
    }
  }

  Future<void> _goChapter(int index) async {
    if (_turning) return;
    if (index < 0 || index >= widget.chapters.length) return;
    final target = widget.chapters[index];
    if (target.id == _chapter.id) return;
    final source = Sources.byKey(widget.sourceKey);
    if (source == null) return;
    final seq = ++_loadSeq;
    setState(() {
      _turning = true;
      _loading = true;
      _error = null;
    });
    try {
      final c = await source.loadChapter(widget.detailId, target.id);
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _chapter = target;
        _content = c;
        _loading = false;
        _turning = false;
      });
      try {
        await _recordProgress();
      } catch (_) {}
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _turning = false;
        _loading = false;
        _error = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final source = Sources.byKey(widget.sourceKey);
    final isNovel = (source?.type ??
            (_content is NovelContent ? MediaType.novel : MediaType.comic)) ==
        MediaType.novel;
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
      appBar: _buildAppBar(base, isNovel, palette),
      body: bodyContent,
      bottomNavigationBar: isNovel ? _buildNovelBottomBar(palette) : null,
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

  PreferredSizeWidget _buildAppBar(
    ThemeData base,
    bool isNovel,
    NovelReaderPalette? palette,
  ) {
    final fg = palette?.foreground ?? base.colorScheme.onSurface;
    if (!isNovel) {
      return AppBar(
        backgroundColor: Colors.transparent,
        title: Text(
          _chapter.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: base.textTheme.titleSmall,
        ),
        actions: [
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
      );
    }

    final shelfItem = _shelfItem;
    final bookmarkIcon = shelfItem == null
        ? Icons.bookmark_add_outlined
        : (shelfItem.favorite ? Icons.bookmark : Icons.bookmark_border);
    final sourceName = Sources.byKey(widget.sourceKey)?.name ?? 'SHIORI';
    final title = widget.bookTitle ?? _chapter.title;
    return AppBar(
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      toolbarHeight: 66,
      centerTitle: true,
      titleSpacing: 0,
      title: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: base.textTheme.titleSmall?.copyWith(
              color: fg,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'READ / $sourceName',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: base.textTheme.labelSmall?.copyWith(
              color: fg.withValues(alpha: .5),
              fontSize: 9.5,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
      actions: [
        IconButton(
          tooltip: shelfItem == null
              ? '加入书架'
              : (shelfItem.favorite ? '取消收藏' : '收藏'),
          icon: Icon(bookmarkIcon, color: fg),
          onPressed: _toggleBookmark,
        ),
        IconButton(
          tooltip: '阅读设置',
          icon: Text(
            'AA',
            style: TextStyle(
              color: fg,
              fontSize: 15,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
          onPressed: _openNovelSettings,
        ),
      ],
    );
  }

  Widget? _buildNovelBottomBar(NovelReaderPalette? palette) {
    final base = Theme.of(context);
    final fg = palette?.foreground ?? base.colorScheme.onSurface;
    final idx = _chapterIndex;
    final hasPrev = idx > 0;
    final hasNext = idx >= 0 && idx < widget.chapters.length - 1;
    final busy = _loading || _turning;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
        child: Row(
          children: [
            IconButton(
              tooltip: '上一章',
              icon: Icon(
                Icons.arrow_back,
                color: fg.withValues(alpha: hasPrev && !busy ? .7 : .22),
              ),
              onPressed:
                  hasPrev && !busy ? () => _goChapter(idx - 1) : null,
            ),
            const Spacer(),
            IconButton(
              tooltip: '目录',
              icon: Icon(
                Icons.menu_book_outlined,
                color: fg.withValues(alpha: .7),
              ),
              onPressed: () => Navigator.of(context).pop(),
            ),
            const Spacer(),
            IconButton(
              tooltip: '下一章',
              icon: Icon(
                Icons.arrow_forward,
                color: fg.withValues(alpha: hasNext && !busy ? .7 : .22),
              ),
              onPressed:
                  hasNext && !busy ? () => _goChapter(idx + 1) : null,
            ),
          ],
        ),
      ),
    );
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
        return _NovelView(
          key: ValueKey('novel-${_chapter.id}'),
          blocks: blocks,
          settings: _novelSettings,
          chapterTitle: _chapter.title,
          chapterIndex: _chapterIndex >= 0 ? _chapterIndex : null,
          chapterGroup: _chapter.group,
        );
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
  const _NovelView({
    super.key,
    required this.blocks,
    required this.settings,
    required this.chapterTitle,
    this.chapterIndex,
    this.chapterGroup,
  });

  final List<Block> blocks;
  final NovelReaderSettings settings;
  final String chapterTitle;
  final int? chapterIndex;
  final String? chapterGroup;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final fg = t.colorScheme.onSurface;

    final normalize = (String s) => s.replaceAll(RegExp(r'\s+'), '');
    final chapterNorm = normalize(chapterTitle);
    final visible = <Block>[];
    var titleConsumed = false;
    for (final b in blocks) {
      if (settings.ignoreBlankParagraphs &&
          b.type != 'img' &&
          (b.text ?? '').trim().isEmpty) {
        continue;
      }
      // EPUB 的章节标题常又作为第一个 <h1> 出现在正文里，避免重复。
      if (!titleConsumed &&
          b.type == 'h' &&
          chapterNorm.isNotEmpty &&
          normalize(b.text ?? '') == chapterNorm) {
        titleConsumed = true;
        continue;
      }
      visible.add(b);
    }

    // 参考 Wenku8 Flutter 的档案式排版：默认使用衬线体，系统没有时回退。
    final serifFamily = settings.fontFamily.isNotEmpty
        ? settings.fontFamily
        : (defaultTargetPlatform == TargetPlatform.iOS
            ? 'Songti SC'
            : 'Noto Serif CJK SC');
    final textStyle = TextStyle(
      color: fg,
      fontSize: settings.fontSize,
      height: settings.lineHeight,
      fontFamily: serifFamily,
      fontFamilyFallback: const [
        'Songti SC',
        'Noto Serif CJK SC',
        'Source Han Serif SC',
        'STSong',
        'SimSun',
        'serif',
      ],
    );
    final labelStyle = t.textTheme.labelSmall?.copyWith(
      color: fg.withValues(alpha: .52),
      fontSize: 11,
      letterSpacing: 1.1,
      fontWeight: FontWeight.w500,
    );
    final titleSize = (settings.fontSize * 1.5).clamp(26.0, 34.0).toDouble();
    final chapterTitleStyle = textStyle.copyWith(
      fontSize: titleSize,
      fontWeight: FontWeight.w700,
      height: 1.35,
    );

    final header = Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                (chapterGroup ?? '').trim().isNotEmpty
                    ? chapterGroup!.trim()
                    : (chapterIndex == null
                        ? ''
                        : '第 ${chapterIndex! + 1} 章'),
                style: labelStyle,
              ),
              const Spacer(),
              Text(
                'CH.${((chapterIndex ?? 0) + 1).toString().padLeft(3, '0')} / TEXT',
                style: labelStyle,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(chapterTitle, style: chapterTitleStyle),
          const SizedBox(height: 22),
        ],
      ),
    );

    return Container(
      color: t.scaffoldBackgroundColor,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: settings.contentWidth),
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(22, 10, 22, 36),
            itemCount: visible.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) return header;
              final b = visible[i - 1];
              switch (b.type) {
                case 'img':
                  return Padding(
                    padding:
                        EdgeInsets.only(bottom: settings.paragraphSpacing + 6),
                    child: BookCover(
                      url: b.url,
                      fit: BoxFit.contain,
                      errorBuilder: (_) => const SizedBox.shrink(),
                    ),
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
                        fontSize: settings.fontSize + 2,
                        fontWeight: FontWeight.w600,
                        height: 1.5,
                      ),
                    ),
                  );
                default:
                  return Padding(
                    padding: EdgeInsets.only(bottom: settings.paragraphSpacing),
                    child: Text(
                      b.text ?? '',
                      style: textStyle,
                      textAlign: TextAlign.justify,
                    ),
                  );
              }
            },
          ),
        ),
      ),
    );
  }
}
