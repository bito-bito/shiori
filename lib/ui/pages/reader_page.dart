import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';

import '../../core/models.dart';
import '../../kira/models/novel_reader_settings.dart';
import '../../kira/theme/novel_reader_theme.dart';
import '../../sources/registry.dart';
import '../../store/stores.dart';
import '../widgets/book_cover.dart';
import '../widgets/comic_image_provider.dart';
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
  final Map<int, GlobalKey> _comicPageKeys = <int, GlobalKey>{};
  int _comicPageCount = 0;
  late ChapterInfo _chapter;
  int _loadSeq = 0;
  bool _turning = false;
  final GlobalKey<_NovelPagedViewState> _pagedViewKey =
      GlobalKey<_NovelPagedViewState>();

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
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _saveComicImage(String url, ComicImageConfig? config) async {
    final messenger = ScaffoldMessenger.of(context);
    final meta = config;
    final overrideUrl = meta?.url;
    final fetchUrl =
        (overrideUrl != null && overrideUrl.isNotEmpty) ? overrideUrl : url;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(const SnackBar(
      content: Text('正在保存图片…'),
      duration: Duration(minutes: 1),
    ));
    try {
      final bytes = await ComicImageProvider(
        url: fetchUrl,
        headers: meta?.headers ?? const {},
        scrambleBlocks: meta?.scrambleBlocks ?? 0,
      ).fetchBytes();
      await Gal.putImageBytes(
        bytes,
        name: 'shiori_${DateTime.now().millisecondsSinceEpoch}',
      );
      if (!mounted) return;
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(const SnackBar(
        content: Text('已保存到相册'),
        duration: Duration(seconds: 2),
      ));
    } catch (e) {
      if (!mounted) return;
      messenger.hideCurrentSnackBar();
      var message = '保存失败：$e';
      if (e is GalException) {
        message = switch (e.type) {
          GalExceptionType.permissionDenied =>
            '没有相册写入权限，请在系统设置里允许 Shiori 访问照片',
          GalExceptionType.notEnoughSpace => '手机存储空间不足，保存失败',
          GalExceptionType.notSupportedFormat => '系统不支持这个图片格式',
          GalExceptionType.unexpected => '保存失败，请稍后再试',
        };
      }
      messenger.showSnackBar(SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 4),
      ));
    }
  }

  int? _visibleComicIndex() {
    final screenHeight = MediaQuery.of(context).size.height;
    int? bestIndex;
    var bestOverlap = 0.0;
    for (final entry in _comicPageKeys.entries) {
      final box = entry.value.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) continue;
      final top = box.localToGlobal(Offset.zero).dy;
      final bottom = top + box.size.height;
      final visibleTop = top.clamp(0.0, screenHeight).toDouble();
      final visibleBottom = bottom.clamp(0.0, screenHeight).toDouble();
      final overlap = visibleBottom - visibleTop;
      if (overlap > bestOverlap) {
        bestOverlap = overlap;
        bestIndex = entry.key;
      }
    }
    return bestIndex;
  }

  void _saveCurrentComicPage() {
    final content = _content;
    if (content is! ComicContent) return;
    if (content.pages.isEmpty) return;
    final index = ReaderPrefsStore.instance.comicMode == 'paged'
        ? (_comicPageController.hasClients
            ? (_comicPageController.page?.round() ?? 0)
            : 0)
        : (_visibleComicIndex() ?? 0);
    if (index < 0 || index >= content.pages.length) return;
    _saveComicImage(
      content.pages[index],
      index < content.imageConfigs.length ? content.imageConfigs[index] : null,
    );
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
      _chapter = target;
      _turning = true;
      _loading = true;
      _error = null;
    });
    try {
      final c = await source.loadChapter(widget.detailId, target.id);
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _content = c;
        _loading = false;
      });
      try {
        await _recordProgress();
      } catch (_) {}
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _turning = false;
      });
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
            tooltip: '保存当前页到相册',
            icon: const Icon(Icons.save_alt),
            onPressed: _saveCurrentComicPage,
          ),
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
    final paged = _novelSettings.mode == NovelReaderMode.paged;

    void goBack() {
      if (paged) {
        final pagedState = _pagedViewKey.currentState;
        if (pagedState != null && pagedState.turnPage(-1)) return;
      }
      if (idx > 0) _goChapter(idx - 1);
    }

    void goForward() {
      if (paged) {
        final pagedState = _pagedViewKey.currentState;
        if (pagedState != null && pagedState.turnPage(1)) return;
      }
      if (idx >= 0 && idx < widget.chapters.length - 1) {
        _goChapter(idx + 1);
      }
    }

    final canPrev = paged ? true : hasPrev;
    final canNext = paged ? true : hasNext;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
        child: Row(
          children: [
            IconButton(
              tooltip: paged ? '上一页' : '上一章',
              icon: Icon(
                Icons.arrow_back,
                color: fg.withValues(alpha: canPrev && !busy ? .7 : .22),
              ),
              onPressed: canPrev && !busy ? goBack : null,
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
              tooltip: paged ? '下一页' : '下一章',
              icon: Icon(
                Icons.arrow_forward,
                color: fg.withValues(alpha: canNext && !busy ? .7 : .22),
              ),
              onPressed: canNext && !busy ? goForward : null,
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
    final s = _novelSettings;
    final pagedKey = s.mode == NovelReaderMode.paged
        ? '-${s.fontSize}-${s.lineHeight}-${s.paragraphSpacing}-${s.contentWidth}-${s.fontFamily}-${s.lightThemeId}-${s.darkThemeId}-${s.ignoreBlankParagraphs}'
        : '';
    switch (content) {
      case ComicContent(:final pages, :final imageConfigs):
        return _buildComic(t, pages, imageConfigs);
      case NovelContent(:final blocks):
        return _NovelView(
          key: ValueKey('novel-${_chapter.id}$pagedKey'),
          blocks: blocks,
          settings: _novelSettings,
          chapterTitle: _chapter.title,
          chapterIndex: _chapterIndex >= 0 ? _chapterIndex : null,
          chapterGroup: _chapter.group,
          pagedKey: _pagedViewKey,
        );
    }
  }

  Widget _buildComic(
    ThemeData t,
    List<String> pages,
    List<ComicImageConfig> configs,
  ) {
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
          final config = i < configs.length ? configs[i] : null;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onLongPress: () => _saveComicImage(pages[i], config),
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
                  child: _ReaderImage(
                    url: pages[i],
                    index: i,
                    contain: true,
                    config: config,
                  ),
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
      itemBuilder: (context, i) {
        final config = i < configs.length ? configs[i] : null;
        final key = _comicPageKeys.putIfAbsent(i, () => GlobalKey());
        return Padding(
          key: key,
          padding: EdgeInsets.symmetric(horizontal: margin),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onLongPress: () => _saveComicImage(pages[i], config),
            child: _ReaderImage(url: pages[i], index: i, config: config),
          ),
        );
      },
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
    this.config,
  });

  final String url;
  final int index;
  final bool contain;
  final ComicImageConfig? config;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final meta = config;
    final overrideUrl = meta?.url;
    final fetchUrl =
        (overrideUrl != null && overrideUrl.isNotEmpty) ? overrideUrl : url;
    final ImageProvider? provider = (meta != null && meta.hasOverrides)
        ? ComicImageProvider(
            url: fetchUrl,
            headers: meta.headers,
            scrambleBlocks: meta.scrambleBlocks,
          )
        : null;
    final fit = contain ? BoxFit.contain : BoxFit.fitWidth;
    final width = contain ? null : double.infinity;

    Widget loadingBuilder(
      BuildContext context,
      Widget child,
      ImageChunkEvent? progress,
    ) {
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
    }

    Widget frameBuilder(
      BuildContext context,
      Widget child,
      int? frame,
      bool wasSynchronouslyLoaded,
    ) {
      if (wasSynchronouslyLoaded || frame != null) return child;
      return const AspectRatio(
        aspectRatio: 2 / 3,
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    Widget errorBuilder(
      BuildContext context,
      Object error,
      StackTrace? stackTrace,
    ) {
      return Container(
        height: 240,
        color: t.colorScheme.surfaceContainerHighest,
        child: const Center(child: Text('图片加载失败')),
      );
    }

    final Widget image = provider == null
        ? Image.network(
            url,
            fit: fit,
            width: width,
            loadingBuilder: loadingBuilder,
            frameBuilder: frameBuilder,
            errorBuilder: errorBuilder,
          )
        : Image(
            image: provider,
            fit: fit,
            width: width,
            loadingBuilder: loadingBuilder,
            frameBuilder: frameBuilder,
            errorBuilder: errorBuilder,
          );

    return Stack(
      children: [
        image,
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
    this.pagedKey,
  });

  final List<Block> blocks;
  final NovelReaderSettings settings;
  final String chapterTitle;
  final int? chapterIndex;
  final String? chapterGroup;
  final GlobalKey<_NovelPagedViewState>? pagedKey;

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
    final labelStyle = (t.textTheme.labelSmall ?? const TextStyle()).copyWith(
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
    final leftLabel = _novelLeftLabel(chapterGroup, chapterIndex);
    final rightLabel = _novelRightLabel(chapterIndex);

    if (settings.mode == NovelReaderMode.paged) {
      return _NovelPagedView(
        key: pagedKey,
        blocks: visible,
        settings: settings,
        textStyle: textStyle,
        labelStyle: labelStyle,
        titleStyle: chapterTitleStyle,
        chapterTitle: chapterTitle,
        leftLabel: leftLabel,
        rightLabel: rightLabel,
      );
    }

    final header = _novelHeaderWidget(
      title: chapterTitle,
      left: leftLabel,
      right: rightLabel,
      labelStyle: labelStyle,
      titleStyle: chapterTitleStyle,
    );
    final headingStyle = textStyle.copyWith(
      fontSize: settings.fontSize + 2,
      fontWeight: FontWeight.w600,
      height: 1.5,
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
                      style: headingStyle,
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

String _novelLeftLabel(String? group, int? index) {
  final g = (group ?? '').trim();
  if (g.isNotEmpty) return g;
  return index == null ? '' : '第 ${index + 1} 章';
}

String _novelRightLabel(int? index) =>
    'CH.${((index ?? 0) + 1).toString().padLeft(3, '0')} / TEXT';

Widget _novelHeaderWidget({
  required String title,
  required String left,
  required String right,
  required TextStyle labelStyle,
  required TextStyle titleStyle,
}) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                left,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: labelStyle,
              ),
            ),
            const SizedBox(width: 12),
            Text(right, maxLines: 1, style: labelStyle),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          title,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: titleStyle,
        ),
        const SizedBox(height: 22),
      ],
    ),
  );
}

double _measureTextHeight(
  String text,
  TextStyle style, {
  required double maxWidth,
  required TextScaler textScaler,
  required TextDirection textDirection,
  int? maxLines,
  TextOverflow? overflow,
  TextAlign? textAlign,
}) {
  if (text.isEmpty) return 0;
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: textDirection,
    textScaler: textScaler,
    maxLines: maxLines,
    ellipsis: overflow == TextOverflow.ellipsis ? '…' : null,
    textAlign: textAlign ?? TextAlign.start,
  )..layout(maxWidth: maxWidth);
  final height = painter.height;
  painter.dispose();
  return height;
}

class _PagedText {
  const _PagedText({
    required this.text,
    required this.style,
    required this.textAlign,
    required this.topSpacing,
    required this.bottomSpacing,
  });

  final String text;
  final TextStyle style;
  final TextAlign textAlign;
  final double topSpacing;
  final double bottomSpacing;
}

class _NovelPage {
  const _NovelPage({this.lines = const [], this.imageUrl});

  final List<_PagedText> lines;
  final String? imageUrl;
}

/// 翻页模式：用 TextPainter 按当前字号/行距/页宽把章节切成页面。
class _NovelPagedView extends StatefulWidget {
  const _NovelPagedView({
    super.key,
    required this.blocks,
    required this.settings,
    required this.textStyle,
    required this.labelStyle,
    required this.titleStyle,
    required this.chapterTitle,
    required this.leftLabel,
    required this.rightLabel,
  });

  final List<Block> blocks;
  final NovelReaderSettings settings;
  final TextStyle textStyle;
  final TextStyle labelStyle;
  final TextStyle titleStyle;
  final String chapterTitle;
  final String leftLabel;
  final String rightLabel;

  @override
  State<_NovelPagedView> createState() => _NovelPagedViewState();
}

class _NovelPagedViewState extends State<_NovelPagedView> {
  final PageController _controller = PageController();
  int _pageCount = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 供阅读器底部箭头调用；返回 false 表示已经到本章最后一页/第一页。
  bool turnPage(int delta) {
    if (!_controller.hasClients || _pageCount <= 0) return false;
    final current = (_controller.page ?? 0).round();
    final target = current + delta;
    if (target < 0 || target >= _pageCount) return false;
    if (widget.settings.instantPageTurn) {
      _controller.jumpToPage(target);
    } else {
      _controller.animateToPage(
        target,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
    HapticFeedback.selectionClick();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    final header = _novelHeaderWidget(
      title: widget.chapterTitle,
      left: widget.leftLabel,
      right: widget.rightLabel,
      labelStyle: widget.labelStyle,
      titleStyle: widget.titleStyle,
    );

    return Container(
      color: t.scaffoldBackgroundColor,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: widget.settings.contentWidth),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final pageWidth = constraints.maxWidth;
              final textWidth = (pageWidth - 44).clamp(0.0, double.infinity);
              const topPadding = 10.0;
              const bottomPadding = 28.0;
              final labelHeight = _measureTextHeight(
                '第 1 章',
                widget.labelStyle,
                maxWidth: textWidth,
                textScaler: textScaler,
                textDirection: textDirection,
                maxLines: 1,
              );
              final titleHeight = _measureTextHeight(
                widget.chapterTitle,
                widget.titleStyle,
                maxWidth: textWidth,
                textScaler: textScaler,
                textDirection: textDirection,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              );
              final headerHeight = labelHeight + 12 + titleHeight + 22 + 4;
              final paginator = _NovelPaginator(
                settings: widget.settings,
                textStyle: widget.textStyle,
                textWidth: textWidth,
                contentHeight: constraints.maxHeight - topPadding - bottomPadding,
                headerHeight: headerHeight,
                textScaler: textScaler,
                textDirection: textDirection,
              );
              final pages = paginator.paginate(widget.blocks);
              _pageCount = pages.length;

              if (_controller.hasClients) {
                final current = (_controller.page ?? 0).round();
                if (current >= pages.length) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && _controller.hasClients) {
                      _controller.jumpToPage(pages.length - 1);
                    }
                  });
                }
              }

              return PageView.builder(
                controller: _controller,
                itemCount: pages.length,
                itemBuilder: (context, index) {
                  final page = pages[index];
                  final isFirst = index == 0;
                  final Widget pageBody;
                  if (page.imageUrl != null) {
                    pageBody = Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (isFirst) header,
                        Expanded(
                          child: Center(
                            child: BookCover(
                              url: page.imageUrl,
                              fit: BoxFit.contain,
                              errorBuilder: (_) => const SizedBox.shrink(),
                            ),
                          ),
                        ),
                      ],
                    );
                  } else {
                    pageBody = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (isFirst) header,
                        for (final line in page.lines)
                          Padding(
                            padding: EdgeInsets.only(
                              top: line.topSpacing,
                              bottom: line.bottomSpacing,
                            ),
                            child: Text(
                              line.text,
                              style: line.style,
                              textAlign: line.textAlign,
                            ),
                          ),
                      ],
                    );
                  }

                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (details) {
                      if (details.localPosition.dx < pageWidth / 3) {
                        turnPage(-1);
                      } else if (details.localPosition.dx > pageWidth * 2 / 3) {
                        turnPage(1);
                      }
                    },
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(22, 10, 22, 28),
                            child: pageBody,
                          ),
                        ),
                        Positioned(
                          right: 22,
                          bottom: 8,
                          child: Text(
                            '${index + 1} / ${pages.length}',
                            style: widget.labelStyle,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

class _NovelPaginator {
  _NovelPaginator({
    required this.settings,
    required this.textStyle,
    required this.textWidth,
    required this.contentHeight,
    required this.headerHeight,
    required this.textScaler,
    required this.textDirection,
  });

  final NovelReaderSettings settings;
  final TextStyle textStyle;
  final double textWidth;
  final double contentHeight;
  final double headerHeight;
  final TextScaler textScaler;
  final TextDirection textDirection;

  late final TextStyle _headingStyle = textStyle.copyWith(
    fontSize: settings.fontSize + 2,
    fontWeight: FontWeight.w600,
    height: 1.5,
  );

  List<_NovelPage> paginate(List<Block> blocks) {
    final pages = <_NovelPage>[];
    var current = <_PagedText>[];
    var used = 0.0;

    double budgetFor(int pageIndex) =>
        contentHeight - (pageIndex == 0 ? headerHeight : 0) - 2.0;

    var budget = budgetFor(0);

    void flushPage() {
      if (current.isNotEmpty) {
        pages.add(_NovelPage(lines: current));
        current = <_PagedText>[];
      }
      used = 0;
      budget = budgetFor(pages.length);
    }

    for (final b in blocks) {
      if (b.type == 'img') {
        if (current.isNotEmpty) {
          pages.add(_NovelPage(lines: current));
          current = <_PagedText>[];
        }
        pages.add(_NovelPage(imageUrl: b.url ?? ''));
        used = 0;
        budget = budgetFor(pages.length);
        continue;
      }
      final raw = b.text ?? '';
      if (raw.trim().isEmpty) continue;
      final isHeading = b.type == 'h';
      final style = isHeading ? _headingStyle : textStyle;
      final align = isHeading ? TextAlign.start : TextAlign.justify;
      final blockTop = isHeading ? settings.fontSize * 0.6 : 0.0;
      final blockBottom = settings.paragraphSpacing;
      var remaining = raw;
      var firstChunk = true;

      while (remaining.isNotEmpty) {
        final top = firstChunk ? blockTop : 0.0;
        final avail = budget - used;
        final fullHeight = _measure(remaining, style, align);
        if (fullHeight + top + blockBottom <= avail) {
          current.add(_PagedText(
            text: remaining,
            style: style,
            textAlign: align,
            topSpacing: top,
            bottomSpacing: blockBottom,
          ));
          used += fullHeight + top + blockBottom;
          break;
        }

        final prefixBudget = avail - top - blockBottom;
        String? prefix;
        if (prefixBudget > 0) {
          prefix = _largestPrefix(remaining, style, align, prefixBudget);
        }
        if (prefix != null &&
            prefix.isNotEmpty &&
            prefix.length < remaining.length) {
          final h = _measure(prefix, style, align);
          current.add(_PagedText(
            text: prefix,
            style: style,
            textAlign: align,
            topSpacing: top,
            bottomSpacing: blockBottom,
          ));
          used += h + top + blockBottom;
          remaining = remaining.substring(prefix.length);
          firstChunk = false;
          flushPage();
          continue;
        }

        if (current.isEmpty) {
          // 第一页有章节头，可能连一行正文都放不下：先放一个只有页眉的
          // 第一页，把正文留到下一页；后面页面若仍然放不下（极小的页高），
          // 直接放整段以避免死循环。
          if (pages.isEmpty) {
            pages.add(const _NovelPage());
            used = 0;
            budget = budgetFor(pages.length);
            continue;
          }
          current.add(_PagedText(
            text: remaining,
            style: style,
            textAlign: align,
            topSpacing: top,
            bottomSpacing: blockBottom,
          ));
          used += fullHeight + top + blockBottom;
          flushPage();
          remaining = '';
          break;
        }
        flushPage();
      }
    }

    if (current.isNotEmpty) pages.add(_NovelPage(lines: current));
    if (pages.isEmpty) pages.add(const _NovelPage());
    return pages;
  }

  double _measure(String text, TextStyle style, TextAlign align) =>
      _measureTextHeight(
        text,
        style,
        maxWidth: textWidth,
        textScaler: textScaler,
        textDirection: textDirection,
        textAlign: align,
      );

  String? _largestPrefix(
    String text,
    TextStyle style,
    TextAlign align,
    double maxHeight,
  ) {
    if (maxHeight <= 0 || text.isEmpty) return null;
    if (_measure(text, style, align) <= maxHeight) return text;
    var lo = 1;
    var hi = text.length - 1;
    var best = 0;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      var cut = mid;
      if (cut > 0 && cut < text.length) {
        final unit = text.codeUnitAt(cut - 1);
        if (unit >= 0xD800 && unit <= 0xDBFF) cut -= 1;
      }
      if (cut <= 0) {
        lo = mid + 1;
        continue;
      }
      final h = _measure(text.substring(0, cut), style, align);
      if (h <= maxHeight) {
        best = cut;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    if (best <= 0) return null;
    if (best < text.length) {
      final unit = text.codeUnitAt(best - 1);
      if (unit >= 0xD800 && unit <= 0xDBFF) best -= 1;
    }
    return best <= 0 ? null : text.substring(0, best);
  }
}
