import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/models.dart';
import '../../kira/models/novel_reader_settings.dart';
import '../../kira/theme/novel_reader_theme.dart';
import '../../sources/registry.dart';
import '../../store/chapter_cache_store.dart';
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
  final _comicScrollController = ScrollController();
  final _novelScrollController = ScrollController();
  final Map<int, GlobalKey> _comicPageKeys = <int, GlobalKey>{};
  int _comicPageCount = 0;
  late ChapterInfo _chapter;
  int _loadSeq = 0;
  bool _turning = false;
  final GlobalKey<_NovelPagedViewState> _pagedViewKey =
      GlobalKey<_NovelPagedViewState>();
  bool _showPanel = false;
  int _comicCurrentPage = 0;
  int _novelPage = 1;
  int _novelPageCount = 0;
  double _novelScrollProgress = 0;
  double _brightness = 1.0;
  double _autoSpeed = 5.0;
  bool _autoRunning = false;
  Timer? _autoTimer;
  bool _downloading = false;
  bool _downloadCancelRequested = false;
  int _downloadDone = 0;
  int _downloadTotal = 0;
  int _downloadSeq = 0;

  @override
  void initState() {
    super.initState();
    _chapter = widget.chapter;
    _brightness = ReaderPrefsStore.instance.brightness;
    _autoSpeed = ReaderPrefsStore.instance.autoSpeed;
    _load();
    _loadNovelSettings();
    ReaderPrefsStore.instance.addListener(_onPrefsChanged);
    ShelfStore.instance.addListener(_onShelfChanged);
    ChapterCacheStore.instance.addListener(_onCacheChanged);
    _comicPageController.addListener(_onComicPageChanged);
    _applySystemUi();
  }

  @override
  void dispose() {
    _cancelAutoTimer();
    ReaderPrefsStore.instance.removeListener(_onPrefsChanged);
    ShelfStore.instance.removeListener(_onShelfChanged);
    ChapterCacheStore.instance.removeListener(_onCacheChanged);
    _comicPageController.dispose();
    _comicScrollController.dispose();
    _novelScrollController.dispose();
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

  void _onCacheChanged() {
    if (mounted) setState(() {});
  }

  void _onComicPageChanged() {
    if (!mounted) return;
    if (_content is! ComicContent) return;
    if (ReaderPrefsStore.instance.comicMode != 'paged') return;
    final page = _comicPageController.hasClients
        ? (_comicPageController.page?.round() ?? 0)
        : 0;
    if (page != _comicCurrentPage) {
      setState(() => _comicCurrentPage = page);
    }
  }

  void _onNovelPageChanged(int page, int total) {
    if (!mounted || _content is! NovelContent) return;
    if (page == _novelPage && total == _novelPageCount) return;
    setState(() {
      _novelPage = page;
      _novelPageCount = total;
    });
  }

  bool _onScrollNotification(ScrollNotification n) {
    if (n.depth != 0) return false;
    final content = _content;
    if (content is ComicContent) {
      if (ReaderPrefsStore.instance.comicMode == 'paged') return false;
      final index = _visibleComicIndex();
      if (index != null && index != _comicCurrentPage) {
        setState(() => _comicCurrentPage = index);
      }
    } else if (content is NovelContent) {
      if (_novelSettings.mode == NovelReaderMode.paged) return false;
      final max = n.metrics.maxScrollExtent;
      final progress = max > 0
          ? (n.metrics.pixels / max).clamp(0.0, 1.0).toDouble()
          : 0.0;
      if ((progress - _novelScrollProgress).abs() > 0.002) {
        setState(() => _novelScrollProgress = progress);
      }
    }
    return false;
  }

  void _togglePanel() {
    setState(() => _showPanel = !_showPanel);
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
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NovelReaderSettingsPage(initial: _novelSettings),
      ),
    );
    try {
      final s = await NovelReaderSettings.load();
      if (mounted) setState(() => _novelSettings = s);
    } catch (_) {}
  }

  Future<void> _openComicSettings() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const ComicReaderSettingsPage()));
  }

  Future<ChapterContent> _loadChapterContent(ChapterInfo target) async {
    final cached = ChapterCacheStore.instance.find(
      widget.sourceKey,
      widget.detailId,
      target.id,
    );
    if (cached != null) {
      try {
        final local = await ChapterCacheStore.instance.loadContent(cached);
        if (local != null) return local;
      } catch (e) {
        debugPrint('读取离线缓存失败: $e');
      }
    }
    final source = Sources.byKey(widget.sourceKey);
    if (source == null) throw Exception('源不存在');
    return source.loadChapter(widget.detailId, target.id);
  }

  void _applyLoadedContent(ChapterContent c) {
    _cancelAutoTimer();
    _downloadSeq++;
    setState(() {
      _content = c;
      _loading = false;
      _turning = false;
      _error = null;
      _autoRunning = false;
      _comicCurrentPage = 0;
      _comicPageCount = c is ComicContent ? c.pages.length : 0;
      _novelPage = 1;
      _novelPageCount = 0;
      _novelScrollProgress = 0;
      _downloading = false;
      _downloadCancelRequested = false;
      _downloadDone = 0;
      _downloadTotal = 0;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_comicPageController.hasClients) _comicPageController.jumpToPage(0);
      if (_comicScrollController.hasClients) _comicScrollController.jumpTo(0);
      if (_novelScrollController.hasClients) _novelScrollController.jumpTo(0);
    });
  }

  Future<void> _load() async {
    final seq = ++_loadSeq;
    try {
      final c = await _loadChapterContent(_chapter);
      if (!mounted || seq != _loadSeq) return;
      _applyLoadedContent(c);
      unawaited(_recordProgress());
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  bool _isRemoteUrl(String url) {
    final u = url.trim();
    return u.startsWith('http://') || u.startsWith('https://');
  }

  File _localFileFor(String url) {
    final u = url.trim();
    if (u.startsWith('file://')) return File.fromUri(Uri.parse(u));
    return File(u);
  }

  Future<Uint8List> _fetchComicBytes(
    String url,
    ComicImageConfig? config,
  ) async {
    final meta = config;
    final overrideUrl = meta?.url;
    final fetchUrl = (overrideUrl != null && overrideUrl.isNotEmpty)
        ? overrideUrl
        : url;
    if (!_isRemoteUrl(fetchUrl)) {
      return _localFileFor(fetchUrl).readAsBytes();
    }
    return ComicImageProvider(
      url: fetchUrl,
      headers: meta?.headers ?? const {},
      scrambleBlocks: meta?.scrambleBlocks ?? 0,
    ).fetchBytes();
  }

  Future<void> _saveComicImage(String url, ComicImageConfig? config) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      const SnackBar(content: Text('正在保存图片…'), duration: Duration(minutes: 1)),
    );
    try {
      final bytes = await _fetchComicBytes(url, config);
      await Gal.putImageBytes(
        bytes,
        name: 'shiori_${DateTime.now().millisecondsSinceEpoch}',
      );
      if (!mounted) return;
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        const SnackBar(content: Text('已保存到相册'), duration: Duration(seconds: 2)),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.hideCurrentSnackBar();
      var message = '保存失败：$e';
      if (e is GalException) {
        message = switch (e.type) {
          GalExceptionType.permissionDenied => '没有相册写入权限，请在系统设置里允许 Shiori 访问照片',
          GalExceptionType.notEnoughSpace => '手机存储空间不足，保存失败',
          GalExceptionType.notSupportedFormat => '系统不支持这个图片格式',
          GalExceptionType.unexpected => '保存失败，请稍后再试',
        };
      }
      messenger.showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 4)),
      );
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
    await HistoryStore.instance.record(
      HistoryItem(
        sourceKey: widget.sourceKey,
        id: widget.detailId,
        title: title.isEmpty ? _chapter.title : title,
        cover: widget.bookCover,
        chapterId: _chapter.id,
        chapterTitle: _chapter.title,
      ),
    );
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
      await shelf.add(
        ShelfItem(
          sourceKey: widget.sourceKey,
          id: widget.detailId,
          title: widget.bookTitle ?? _chapter.title,
          cover: widget.bookCover,
          author: widget.bookAuthor,
          lastChapter: _chapter.title,
        ),
      );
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

  bool get _hasContent => _content != null && !_loading && _error == null;

  bool get _isPaged {
    final content = _content;
    if (content is ComicContent) {
      return ReaderPrefsStore.instance.comicMode == 'paged';
    }
    if (content is NovelContent) {
      return _novelSettings.mode == NovelReaderMode.paged;
    }
    return false;
  }

  int get _currentComicPageIndex {
    final content = _content;
    if (content is! ComicContent || content.pages.isEmpty) return 0;
    if (ReaderPrefsStore.instance.comicMode == 'paged') {
      if (_comicPageController.hasClients) {
        return (_comicPageController.page?.round() ?? 0)
            .clamp(0, content.pages.length - 1)
            .toInt();
      }
      return 0;
    }
    return (_visibleComicIndex() ?? _comicCurrentPage)
        .clamp(0, content.pages.length - 1)
        .toInt();
  }

  double get _panelProgress {
    final content = _content;
    if (content is ComicContent) {
      final total = content.pages.length;
      if (total <= 1) return 0;
      return (_currentComicPageIndex / (total - 1)).clamp(0, 1).toDouble();
    }
    if (content is NovelContent) {
      if (_novelSettings.mode == NovelReaderMode.paged) {
        if (_novelPageCount <= 1) return 0;
        return ((_novelPage - 1) / (_novelPageCount - 1))
            .clamp(0, 1)
            .toDouble();
      }
      return _novelScrollProgress.clamp(0, 1).toDouble();
    }
    return 0;
  }

  String get _panelProgressLabel {
    final content = _content;
    if (content is ComicContent) {
      return '${_currentComicPageIndex + 1} / ${content.pages.length}';
    }
    if (content is NovelContent) {
      if (_novelSettings.mode == NovelReaderMode.paged) {
        return _novelPageCount > 0 ? '$_novelPage / $_novelPageCount' : '';
      }
      return '${(_novelScrollProgress * 100).round()}%';
    }
    return '';
  }

  String get _panelChapterLabel {
    final title = _chapter.title.trim();
    if (title.isNotEmpty) return title;
    final index = _chapterIndex;
    if (index < 0) return '';
    return '第 ${index + 1} ${_content is NovelContent ? '章' : '话'}';
  }

  void _seekToProgress(double value) {
    final v = value.clamp(0, 1).toDouble();
    final content = _content;
    if (content is ComicContent) {
      final total = content.pages.length;
      if (total <= 1) return;
      final page = (v * (total - 1)).round();
      _jumpToComicPage(page);
      return;
    }
    if (content is NovelContent) {
      if (_novelSettings.mode == NovelReaderMode.paged) {
        final state = _pagedViewKey.currentState;
        if (state == null || state.pageCount <= 1) return;
        final page = (v * (state.pageCount - 1)).round();
        state.jumpToPage(page);
      } else if (_novelScrollController.hasClients) {
        final max = _novelScrollController.position.maxScrollExtent;
        if (max > 0) _novelScrollController.jumpTo(v * max);
      }
    }
  }

  void _jumpToComicPage(int page) {
    final content = _content;
    if (content is! ComicContent || content.pages.isEmpty) return;
    final total = content.pages.length;
    final target = page.clamp(0, total - 1).toInt();
    if (ReaderPrefsStore.instance.comicMode == 'paged') {
      if (_comicPageController.hasClients) {
        _comicPageController.jumpToPage(target);
      }
      return;
    }

    final contextForKey = _comicPageKeys[target]?.currentContext;
    if (contextForKey != null) {
      Scrollable.ensureVisible(
        contextForKey,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        alignment: 0.0,
      );
      return;
    }
    if (!_comicScrollController.hasClients) return;
    final max = _comicScrollController.position.maxScrollExtent;
    if (max <= 0) return;
    final denominator = total > 1 ? total - 1 : 1;
    _comicScrollController.jumpTo(max * target / denominator);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _comicPageKeys[target]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          alignment: 0.0,
        );
      }
    });
  }

  void _snack(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _toggleFavorite() async {
    final uid = '${widget.sourceKey}::${widget.detailId}';
    final shelf = ShelfStore.instance;
    final existing = _shelfItem;
    if (existing == null) {
      await shelf.add(
        ShelfItem(
          sourceKey: widget.sourceKey,
          id: widget.detailId,
          title: widget.bookTitle ?? _chapter.title,
          cover: widget.bookCover,
          author: widget.bookAuthor,
          lastChapter: _chapter.title,
          favorite: true,
        ),
      );
      _snack('已收藏');
    } else {
      await shelf.toggleFavorite(uid);
      _snack(existing.favorite ? '已取消收藏' : '已收藏');
    }
  }

  Future<void> _startDownload() async {
    final content = _content;
    if (content == null) return;
    if (_downloading) {
      _downloadCancelRequested = true;
      setState(() {});
      return;
    }
    final seq = ++_downloadSeq;
    setState(() {
      _downloading = true;
      _downloadCancelRequested = false;
      _downloadDone = 0;
      _downloadTotal = 0;
    });
    try {
      final entry = await ChapterCacheStore.instance.saveChapter(
        sourceKey: widget.sourceKey,
        detailId: widget.detailId,
        chapterId: _chapter.id,
        workTitle: (widget.bookTitle ?? _chapter.title).trim(),
        chapterTitle: _chapter.title,
        kind: content is ComicContent ? 'comic' : 'novel',
        chapterIndex: _chapter.index,
        content: content,
        chapterGroup: _chapter.group,
        author: widget.bookAuthor,
        cover: widget.bookCover,
        onProgress: (done, total) {
          if (!mounted || seq != _downloadSeq) return;
          if (done == _downloadDone && total == _downloadTotal) return;
          setState(() {
            _downloadDone = done;
            _downloadTotal = total;
          });
        },
        isCancelled: () => _downloadCancelRequested,
      );
      if (!mounted || seq != _downloadSeq) return;
      setState(() => _downloading = false);
      _snack(entry == null ? '已取消下载' : '已下载，可离线阅读');
    } catch (e) {
      if (!mounted || seq != _downloadSeq) return;
      setState(() => _downloading = false);
      _snack('下载失败：$e');
    }
  }

  Future<void> _removeCurrentDownload() async {
    final entry = ChapterCacheStore.instance.find(
      widget.sourceKey,
      widget.detailId,
      _chapter.id,
    );
    if (entry == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除离线缓存'),
        content: Text('删除「${_chapter.title}」的本地缓存？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ChapterCacheStore.instance.remove(entry);
    _snack('已删除离线缓存');
  }

  Rect _shareOrigin() {
    final size = MediaQuery.of(context).size;
    return Rect.fromCenter(
      center: Offset(size.width / 2, size.height / 2),
      width: 1,
      height: 1,
    );
  }

  String _imageExtension(Uint8List bytes) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'jpg';
    }
    if (bytes.length >= 6 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46) {
      return 'gif';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'webp';
    }
    return 'img';
  }

  Future<void> _shareCurrent() async {
    final content = _content;
    if (content == null) return;
    final origin = _shareOrigin();
    try {
      if (content is ComicContent) {
        final index = _currentComicPageIndex;
        if (index < 0 || index >= content.pages.length) return;
        final config = index < content.imageConfigs.length
            ? content.imageConfigs[index]
            : null;
        final url = content.pages[index];
        final fetchUrl = (config?.url?.isNotEmpty ?? false)
            ? config!.url!
            : url;
        String sharePath;
        if (!_isRemoteUrl(fetchUrl)) {
          sharePath = _localFileFor(fetchUrl).path;
          if (!await File(sharePath).exists()) {
            _snack('图片文件不存在');
            return;
          }
        } else {
          final bytes = await _fetchComicBytes(url, config);
          if (!mounted) return;
          final temp = await getTemporaryDirectory();
          sharePath =
              '${temp.path}/shiori_share_${DateTime.now().millisecondsSinceEpoch}.${_imageExtension(bytes)}';
          await File(sharePath).writeAsBytes(bytes);
        }
        if (!mounted) return;
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(sharePath)],
            text: '${widget.bookTitle ?? _chapter.title} · ${_chapter.title}',
            sharePositionOrigin: origin,
          ),
        );
      } else {
        final book = (widget.bookTitle ?? _chapter.title).trim();
        final text = book == _chapter.title
            ? _chapter.title
            : '$book\n${_chapter.title}';
        await SharePlus.instance.share(
          ShareParams(text: text, sharePositionOrigin: origin),
        );
      }
    } catch (e) {
      _snack('分享失败：$e');
    }
  }

  void _cancelAutoTimer() {
    _autoTimer?.cancel();
    _autoTimer = null;
  }

  Duration get _autoPageInterval {
    final ms = (9000 - (_autoSpeed - 1) * 800)
        .round()
        .clamp(1200, 9000)
        .toInt();
    return Duration(milliseconds: ms);
  }

  double get _autoScrollPixelsPerSecond => 60 + (_autoSpeed - 1) * 30;

  void _finishAuto() {
    _cancelAutoTimer();
    if (!mounted) return;
    if (_autoRunning) setState(() => _autoRunning = false);
  }

  void _startAutoTimer() {
    _cancelAutoTimer();
    if (!_autoRunning || _content == null) return;
    if (_isPaged) {
      _autoTimer = Timer.periodic(_autoPageInterval, (_) => _autoAdvancePage());
    } else {
      _autoTimer = Timer.periodic(
        const Duration(milliseconds: 50),
        (_) => _autoScrollTick(),
      );
    }
  }

  void _toggleAuto() {
    if (!_hasContent) return;
    if (_autoRunning) {
      _cancelAutoTimer();
      setState(() => _autoRunning = false);
      return;
    }
    setState(() => _autoRunning = true);
    _startAutoTimer();
  }

  void _autoAdvancePage() {
    final content = _content;
    var advanced = false;
    if (content is ComicContent) {
      advanced =
          ReaderPrefsStore.instance.comicMode == 'paged' && _turnComic(1);
    } else if (content is NovelContent) {
      advanced =
          _novelSettings.mode == NovelReaderMode.paged &&
          (_pagedViewKey.currentState?.turnPage(1) ?? false);
    }
    if (!advanced) _finishAuto();
  }

  void _autoScrollTick() {
    final content = _content;
    final controller = content is ComicContent
        ? _comicScrollController
        : content is NovelContent
        ? _novelScrollController
        : null;
    if (controller == null || !controller.hasClients) {
      _finishAuto();
      return;
    }
    final position = controller.position;
    if (position.pixels >= position.maxScrollExtent - 0.5) {
      _finishAuto();
      return;
    }
    final step = _autoScrollPixelsPerSecond * 0.05;
    controller.jumpTo(
      (position.pixels + step)
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble(),
    );
  }

  Future<void> _goChapter(int index) async {
    if (_turning) return;
    if (index < 0 || index >= widget.chapters.length) return;
    final target = widget.chapters[index];
    if (target.id == _chapter.id) return;
    final seq = ++_loadSeq;
    _cancelAutoTimer();
    setState(() {
      _chapter = target;
      _turning = true;
      _loading = true;
      _error = null;
      _autoRunning = false;
      _downloadSeq++;
      _downloading = false;
      _downloadCancelRequested = false;
      _downloadDone = 0;
      _downloadTotal = 0;
    });
    try {
      final c = await _loadChapterContent(target);
      if (!mounted || seq != _loadSeq) return;
      _applyLoadedContent(c);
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
    final cached = ChapterCacheStore.instance.find(
      widget.sourceKey,
      widget.detailId,
      _chapter.id,
    );
    final isNovel =
        (source?.type ??
            (_content is NovelContent
                ? MediaType.novel
                : _content is ComicContent
                ? MediaType.comic
                : (cached != null && !cached.isComic
                      ? MediaType.novel
                      : MediaType.comic))) ==
        MediaType.novel;
    final palette = isNovel
        ? NovelReaderPalette.resolve(
            _novelSettings,
            MediaQuery.platformBrightnessOf(context),
          )
        : null;
    final prefs = ReaderPrefsStore.instance;

    Widget bodyContent = _loading
        ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
        : _error != null
        ? _errorView(base)
        : _buildContent(base, _content!);

    bodyContent = NotificationListener<ScrollNotification>(
      onNotification: _onScrollNotification,
      child: bodyContent,
    );

    // 阅读器亮度与漫画夜间减光一起合成为内容区的一层暗色遮罩。
    final dimFromBrightness = (1.0 - _brightness).clamp(0.0, 0.9);
    final dimFromNight = (!isNovel && prefs.nightDim) ? 0.30 : 0.0;
    final dim = (1.0 - (1.0 - dimFromBrightness) * (1.0 - dimFromNight))
        .clamp(0.0, 0.92)
        .toDouble();
    if (dim > 0.002) {
      bodyContent = Stack(
        children: [
          Positioned.fill(child: bodyContent),
          Positioned.fill(
            child: IgnorePointer(
              child: ColoredBox(color: Colors.black.withValues(alpha: dim)),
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

    Widget result = Stack(
      children: [
        Positioned.fill(child: body),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: ExcludeSemantics(
            excluding: !_showPanel,
            child: IgnorePointer(
              ignoring: !_showPanel,
              child: AnimatedSlide(
                offset: _showPanel ? Offset.zero : const Offset(0, 1),
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                child: _buildReaderPanel(),
              ),
            ),
          ),
        ),
      ],
    );

    if (palette != null) {
      result = Theme(
        data: palette
            .applyTo(base)
            .copyWith(scaffoldBackgroundColor: palette.background),
        child: result,
      );
    }
    return result;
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
          tooltip: '返回目录',
          icon: Icon(Icons.list, color: fg),
          onPressed: () => Navigator.of(context).pop(),
        ),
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

  Widget _buildReaderPanel() {
    const accent = Color(0xFF4C8DFF);
    const white = Colors.white;
    const white70 = Color(0xB3FFFFFF);
    const white38 = Color(0x61FFFFFF);
    const white12 = Color(0x1FFFFFFF);
    final busy = _loading || _turning;
    final hasContent = _hasContent;
    final favorite = _shelfItem?.favorite == true;
    final downloaded = ChapterCacheStore.instance.contains(
      widget.sourceKey,
      widget.detailId,
      _chapter.id,
    );
    final idx = _chapterIndex;
    final canPrev = idx > 0;
    final canNext = idx >= 0 && idx < widget.chapters.length - 1;

    final sliderTheme = SliderTheme.of(context).copyWith(
      trackHeight: 2.5,
      activeTrackColor: accent,
      inactiveTrackColor: white12,
      thumbColor: white,
      overlayColor: accent.withValues(alpha: .18),
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
      valueIndicatorColor: accent,
      valueIndicatorTextStyle: const TextStyle(color: white, fontSize: 11),
    );

    Widget slider(Widget child) => SliderTheme(data: sliderTheme, child: child);

    Widget progressRow() {
      if (!_downloading || !_showPanel) return const SizedBox.shrink();
      final total = _downloadTotal;
      final value = total > 0 ? _downloadDone / total : null;
      return Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 2),
        child: Row(
          children: [
            const Icon(Icons.downloading, size: 16, color: accent),
            const SizedBox(width: 8),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  minHeight: 4,
                  value: value,
                  backgroundColor: white12,
                  color: accent,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              total > 0 ? '$_downloadDone / $total' : '准备中',
              style: const TextStyle(color: white70, fontSize: 11),
            ),
          ],
        ),
      );
    }

    Widget autoSpeedRow() {
      if (!_autoRunning) return const SizedBox.shrink();
      return Row(
        children: [
          const Text('自动速度', style: TextStyle(color: white70, fontSize: 11)),
          Expanded(
            child: slider(
              Slider(
                value: _autoSpeed,
                min: 1,
                max: 10,
                divisions: 9,
                onChanged: (v) => setState(() => _autoSpeed = v),
                onChangeEnd: (v) {
                  unawaited(ReaderPrefsStore.instance.setAutoSpeed(v));
                  if (_autoRunning) _startAutoTimer();
                },
              ),
            ),
          ),
          SizedBox(
            width: 30,
            child: Text(
              '${_autoSpeed.round()}x',
              textAlign: TextAlign.right,
              style: const TextStyle(color: white70, fontSize: 11),
            ),
          ),
        ],
      );
    }

    return Material(
      color: const Color(0xF2181B20),
      elevation: 18,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 34,
                height: 4,
                decoration: BoxDecoration(
                  color: white38,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(
                    Icons.brightness_6_outlined,
                    size: 18,
                    color: white70,
                  ),
                  Expanded(
                    child: slider(
                      Slider(
                        value: _brightness,
                        min: 0.1,
                        max: 1,
                        onChanged: (v) => setState(() => _brightness = v),
                        onChangeEnd: (v) {
                          unawaited(ReaderPrefsStore.instance.setBrightness(v));
                        },
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 38,
                    child: Text(
                      '${(_brightness * 100).round()}%',
                      textAlign: TextAlign.right,
                      style: const TextStyle(color: white, fontSize: 12),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _panelChapterLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: white70,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    _panelProgressLabel,
                    style: const TextStyle(
                      color: white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  IconButton(
                    tooltip: '上一话',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 40,
                      minHeight: 40,
                    ),
                    icon: Icon(
                      Icons.skip_previous_rounded,
                      color: canPrev && !busy ? white70 : white38,
                    ),
                    onPressed: canPrev && !busy
                        ? () => _goChapter(idx - 1)
                        : null,
                  ),
                  Expanded(
                    child: slider(
                      Slider(
                        value: _panelProgress.clamp(0, 1).toDouble(),
                        onChanged: hasContent ? _seekToProgress : null,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '下一话',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 40,
                      minHeight: 40,
                    ),
                    icon: Icon(
                      Icons.skip_next_rounded,
                      color: canNext && !busy ? white70 : white38,
                    ),
                    onPressed: canNext && !busy
                        ? () => _goChapter(idx + 1)
                        : null,
                  ),
                ],
              ),
              progressRow(),
              autoSpeedRow(),
              const SizedBox(height: 2),
              Row(
                children: [
                  Expanded(
                    child: _ReaderPanelAction(
                      icon: Icon(
                        favorite ? Icons.favorite : Icons.favorite_border,
                        size: 22,
                      ),
                      label: favorite ? '已收藏' : '收藏',
                      color: favorite ? accent : white70,
                      onPressed: _toggleFavorite,
                    ),
                  ),
                  Expanded(
                    child: _ReaderPanelAction(
                      icon: _downloading && _showPanel
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                value: _downloadTotal > 0
                                    ? _downloadDone / _downloadTotal
                                    : null,
                                backgroundColor: white12,
                                color: accent,
                              ),
                            )
                          : Icon(
                              downloaded
                                  ? Icons.download_done
                                  : Icons.download_outlined,
                              size: 22,
                            ),
                      label: _downloading ? '取消' : (downloaded ? '已下载' : '下载'),
                      color: downloaded ? accent : white70,
                      onPressed: !hasContent
                          ? null
                          : () {
                              if (_downloading) {
                                _startDownload();
                              } else if (downloaded) {
                                unawaited(_removeCurrentDownload());
                              } else {
                                unawaited(_startDownload());
                              }
                            },
                    ),
                  ),
                  Expanded(
                    child: _ReaderPanelAction(
                      icon: const Icon(Icons.share_outlined, size: 22),
                      label: '分享',
                      color: white70,
                      onPressed: hasContent ? _shareCurrent : null,
                    ),
                  ),
                  Expanded(
                    child: _ReaderPanelAction(
                      icon: Icon(
                        _autoRunning
                            ? Icons.pause_circle_outline
                            : Icons.play_circle_outline,
                        size: 23,
                      ),
                      label: _autoRunning ? '暂停' : '自动',
                      color: _autoRunning ? accent : white70,
                      onPressed: hasContent ? _toggleAuto : null,
                    ),
                  ),
                ],
              ),
            ],
          ),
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
            Icon(
              Icons.cloud_off,
              size: 44,
              color: t.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: t.textTheme.bodySmall?.copyWith(
                color: t.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () {
                setState(() {
                  _loading = true;
                  _error = null;
                });
                _load();
              },
              child: const Text('重试'),
            ),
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
          scrollController: _novelScrollController,
          onCenterTap: _togglePanel,
          onPageChanged: _onNovelPageChanged,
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
            onTapUp: (d) {
              final w = MediaQuery.of(context).size.width;
              if (d.localPosition.dx < w / 3) {
                if (prefs.clickTurn) _turnComic(-1);
              } else if (d.localPosition.dx > w * 2 / 3) {
                if (prefs.clickTurn) _turnComic(1);
              } else {
                _togglePanel();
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
    // 连续滚动本身支持双向滚动；这里不再给每一页的长按手势，
    // 长按识别器会和 ListView 的纵向拖动竞争，且用户反馈过反向滚动失效。
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: _togglePanel,
      child: ListView.builder(
        key: PageStorageKey<String>(
          'comic::${widget.sourceKey}::${widget.detailId}::${_chapter.id}',
        ),
        controller: _comicScrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        itemCount: pages.length,
        itemBuilder: (context, i) {
          final config = i < configs.length ? configs[i] : null;
          final key = _comicPageKeys.putIfAbsent(i, () => GlobalKey());
          return Padding(
            key: key,
            padding: EdgeInsets.symmetric(horizontal: margin),
            child: _ReaderImage(url: pages[i], index: i, config: config),
          );
        },
      ),
    );
  }

  bool _turnComic(int delta) {
    if (!_comicPageController.hasClients) return false;
    final current =
        _comicPageController.page?.round() ?? _comicPageController.initialPage;
    final target = current + delta;
    if (target < 0 || (_comicPageCount > 0 && target >= _comicPageCount)) {
      return false;
    }
    final animate = ReaderPrefsStore.instance.pageAnimation;
    _comicPageController.animateToPage(
      target,
      duration: animate ? const Duration(milliseconds: 260) : Duration.zero,
      curve: Curves.easeOut,
    );
    return true;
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
    final fetchUrl = (overrideUrl != null && overrideUrl.isNotEmpty)
        ? overrideUrl
        : url;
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

    final isRemote =
        fetchUrl.startsWith('http://') || fetchUrl.startsWith('https://');
    final Widget image;
    if (provider != null) {
      image = Image(
        image: provider,
        fit: fit,
        width: width,
        loadingBuilder: loadingBuilder,
        frameBuilder: frameBuilder,
        errorBuilder: errorBuilder,
      );
    } else if (isRemote) {
      image = Image.network(
        fetchUrl,
        fit: fit,
        width: width,
        loadingBuilder: loadingBuilder,
        frameBuilder: frameBuilder,
        errorBuilder: errorBuilder,
      );
    } else {
      final file = fetchUrl.startsWith('file://')
          ? File.fromUri(Uri.parse(fetchUrl))
          : File(fetchUrl);
      image = Image.file(
        file,
        fit: fit,
        width: width,
        frameBuilder: frameBuilder,
        errorBuilder: errorBuilder,
      );
    }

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
            child: Text(
              '${index + 1}',
              style: const TextStyle(color: Colors.white70, fontSize: 11),
            ),
          ),
        ),
      ],
    );
  }
}

class _ReaderPanelAction extends StatelessWidget {
  const _ReaderPanelAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.color = const Color(0xB3FFFFFF),
  });

  final Widget icon;
  final String label;
  final VoidCallback? onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(height: 24, child: Center(child: icon)),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: enabled ? color : const Color(0x61FFFFFF),
              ),
            ),
          ],
        ),
      ),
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
    this.scrollController,
    this.onCenterTap,
    this.onPageChanged,
  });

  final List<Block> blocks;
  final NovelReaderSettings settings;
  final String chapterTitle;
  final int? chapterIndex;
  final String? chapterGroup;
  final GlobalKey<_NovelPagedViewState>? pagedKey;
  final ScrollController? scrollController;
  final VoidCallback? onCenterTap;
  final void Function(int page, int total)? onPageChanged;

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
        onCenterTap: onCenterTap,
        onPageChanged: onPageChanged,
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
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: onCenterTap,
            child: ListView.builder(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(22, 10, 22, 36),
              itemCount: visible.length + 1,
              itemBuilder: (context, i) {
                if (i == 0) return header;
                final b = visible[i - 1];
                switch (b.type) {
                  case 'img':
                    return Padding(
                      padding: EdgeInsets.only(
                        bottom: settings.paragraphSpacing + 6,
                      ),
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
                      child: Text(b.text ?? '', style: headingStyle),
                    );
                  default:
                    return Padding(
                      padding: EdgeInsets.only(
                        bottom: settings.paragraphSpacing,
                      ),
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
    this.onCenterTap,
    this.onPageChanged,
  });

  final List<Block> blocks;
  final NovelReaderSettings settings;
  final TextStyle textStyle;
  final TextStyle labelStyle;
  final TextStyle titleStyle;
  final String chapterTitle;
  final String leftLabel;
  final String rightLabel;
  final VoidCallback? onCenterTap;
  final void Function(int page, int total)? onPageChanged;

  @override
  State<_NovelPagedView> createState() => _NovelPagedViewState();
}

class _NovelPagedViewState extends State<_NovelPagedView> {
  final PageController _controller = PageController();
  int _pageCount = 0;
  int _lastReportedPage = 0;
  int _lastReportedTotal = 0;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_reportPage);
  }

  @override
  void dispose() {
    _controller.removeListener(_reportPage);
    _controller.dispose();
    super.dispose();
  }

  void _reportPage() {
    if (!mounted || _pageCount <= 0) return;
    final page = _controller.hasClients
        ? ((_controller.page ?? 0).round() + 1).clamp(1, _pageCount)
        : 1;
    if (page == _lastReportedPage && _pageCount == _lastReportedTotal) return;
    _lastReportedPage = page;
    _lastReportedTotal = _pageCount;
    widget.onPageChanged?.call(page, _pageCount);
  }

  int get currentPage => _controller.hasClients
      ? ((_controller.page ?? 0).round() + 1).clamp(1, _pageCount)
      : 1;

  int get pageCount => _pageCount;

  /// 供阅读器底部箭头或进度条调用；返回 false 表示已经到本章最后一页/第一页。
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

  void jumpToPage(int index) {
    if (!_controller.hasClients || _pageCount <= 0) return;
    final target = index.clamp(0, _pageCount - 1);
    _controller.jumpToPage(target);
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
                contentHeight:
                    constraints.maxHeight - topPadding - bottomPadding,
                headerHeight: headerHeight,
                textScaler: textScaler,
                textDirection: textDirection,
              );
              final pages = paginator.paginate(widget.blocks);
              _pageCount = pages.length;
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => _reportPage(),
              );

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
                onPageChanged: (_) => _reportPage(),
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
                      } else {
                        widget.onCenterTap?.call();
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
          current.add(
            _PagedText(
              text: remaining,
              style: style,
              textAlign: align,
              topSpacing: top,
              bottomSpacing: blockBottom,
            ),
          );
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
          current.add(
            _PagedText(
              text: prefix,
              style: style,
              textAlign: align,
              topSpacing: top,
              bottomSpacing: blockBottom,
            ),
          );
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
          current.add(
            _PagedText(
              text: remaining,
              style: style,
              textAlign: align,
              topSpacing: top,
              bottomSpacing: blockBottom,
            ),
          );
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
