import 'dart:io';

import 'package:flutter/material.dart';

import '../../local/local_store.dart';

/// 封面 / 插图：http(s) 走网络，其余当作本地文件路径。
/// 导入的本地书封面、EPUB 内插图都通过它显示。
class BookCover extends StatelessWidget {
  const BookCover({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.errorBuilder,
  });

  final String? url;
  final BoxFit fit;
  final WidgetBuilder? errorBuilder;

  @override
  Widget build(BuildContext context) {
    final u = url?.trim() ?? '';
    Widget fallback(BuildContext c) =>
        errorBuilder?.call(c) ??
        Container(color: Theme.of(c).colorScheme.surfaceContainerHighest);
    if (u.isEmpty) return fallback(context);
    if (u.startsWith('http://') || u.startsWith('https://')) {
      return Image.network(
        u,
        fit: fit,
        errorBuilder: (c, _, __) => fallback(c),
      );
    }
    final resolved = File(u).existsSync()
        ? u
        : (LocalBookStore.instance.resolveLocalAsset(u) ?? u);
    return Image.file(
      File(resolved),
      fit: fit,
      errorBuilder: (c, _, __) => fallback(c),
    );
  }
}
