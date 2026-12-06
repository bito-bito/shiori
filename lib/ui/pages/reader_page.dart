import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../sources/registry.dart';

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

  @override
  void initState() {
    super.initState();
    _load();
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
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text(widget.chapter.title,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleSmall),
        actions: [
          IconButton(
            tooltip: '返回目录',
            icon: const Icon(Icons.list),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : _error != null
              ? _errorView(t)
              : _buildContent(t, _content!),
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
            Text(_error!, textAlign: TextAlign.center,
                style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: () {
              setState(() {
                _loading = true;
                _error = null;
              });
              _load();
            }, child: const Text('重试')),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(ThemeData t, ChapterContent content) {
    switch (content) {
      case ComicContent(:final pages):
        return _ComicView(pages: pages);
      case NovelContent(:final blocks):
        return _NovelView(blocks: blocks);
    }
  }
}

class _ComicView extends StatelessWidget {
  const _ComicView({required this.pages});

  final List<String> pages;

  @override
  Widget build(BuildContext context) {
    if (pages.isEmpty) {
      return const Center(child: Text('这一话没有图片'));
    }
    return ListView.builder(
      padding: EdgeInsets.zero,
      itemCount: pages.length,
      itemBuilder: (context, i) => _ReaderImage(url: pages[i], index: i),
    );
  }
}

class _ReaderImage extends StatelessWidget {
  const _ReaderImage({required this.url, required this.index});

  final String url;
  final int index;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Stack(
      children: [
        Image.network(
          url,
          fit: BoxFit.fitWidth,
          width: double.infinity,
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
                        : progress.cumulativeBytesLoaded / progress.expectedTotalBytes!,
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

class _NovelView extends StatelessWidget {
  const _NovelView({required this.blocks});

  final List<Block> blocks;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 48),
      itemCount: blocks.length,
      itemBuilder: (context, i) {
        final b = blocks[i];
        switch (b.type) {
          case 'img':
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Image.network(b.url ?? '', fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink()),
            );
          case 'h':
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(b.text ?? '', style: t.textTheme.titleMedium),
            );
          default:
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                b.text ?? '',
                style: t.textTheme.bodyMedium?.copyWith(height: 1.9, fontSize: 16),
              ),
            );
        }
      },
    );
  }
}
