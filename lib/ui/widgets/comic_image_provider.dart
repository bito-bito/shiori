import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/net_config.dart';

const _defaultImageUserAgent =
    'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) '
    'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 '
    'Mobile/15E148 Safari/604.1';

http.Client? _sharedImageClient;
String _sharedImageClientKey = '';

http.Client _imageClient() {
  final config = NetConfig.instance;
  final key = '${config.manualProxy}|${config.proxyHost}|${config.proxyPort}|${config.timeoutSec}';
  if (_sharedImageClient == null || _sharedImageClientKey != key) {
    _sharedImageClient?.close();
    _sharedImageClient = config.createClient();
    _sharedImageClientKey = key;
  }
  return _sharedImageClient!;
}

/// Venera 源的漫画图片加载器：带源要求的请求头，并支持纵向分块倒序还原。
class ComicImageProvider extends ImageProvider<ComicImageKey> {
  ComicImageProvider({
    required this.url,
    Map<String, String> headers = const {},
    this.scrambleBlocks = 0,
  }) : headers = Map.unmodifiable(headers);

  /// 最终请求地址（可能来自源 onImageLoad 的 url 覆盖）。
  final String url;

  final Map<String, String> headers;
  final int scrambleBlocks;

  @override
  Future<ComicImageKey> obtainKey(ImageConfiguration configuration) async =>
      ComicImageKey(
        url: url,
        headers: headers,
        scrambleBlocks: scrambleBlocks,
      );

  @override
  ImageStreamCompleter loadImage(
    ComicImageKey key,
    ImageDecoderCallback decode,
  ) {
    Iterable<DiagnosticsNode> informationCollector() => [
          ErrorDescription('图片地址：${key.url}'),
        ];
    if (key.scrambleBlocks > 1) {
      return OneFrameImageStreamCompleter(
        _loadSingleFrame(key, decode),
        informationCollector: informationCollector,
      );
    }
    return MultiFrameImageStreamCompleter(
      codec: _loadCodec(key, decode),
      scale: 1.0,
      debugLabel: key.url,
      informationCollector: informationCollector,
    );
  }

  Future<Uint8List> _download(ComicImageKey key) async {
    final client = _imageClient();
    final headers = <String, String>{};
    const skipped = {
      'accept',
      'accept-encoding',
      'connection',
      'keep-alive',
      'proxy-connection',
      'content-length',
      'transfer-encoding',
      'upgrade',
      'host',
    };
    for (final entry in key.headers.entries) {
      if (skipped.contains(entry.key.toLowerCase())) continue;
      headers[entry.key] = entry.value;
    }
    // Flutter 的图片解码器不支持 AVIF；不让 CDN 按源的浏览器 Accept 协商成 AVIF。
    headers['Accept'] =
        'image/jpeg,image/png,image/gif,image/webp,*/*;q=0.5';
    if (!headers.keys.any((k) => k.toLowerCase() == 'user-agent')) {
      headers['User-Agent'] = _defaultImageUserAgent;
    }
    final res = await client
        .get(Uri.parse(key.url), headers: headers)
        .timeout(NetConfig.instance.timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('图片请求失败：HTTP ${res.statusCode}');
    }
    return res.bodyBytes;
  }

  /// 下载当前图片，供「保存到相册」使用。
  ///
  /// 普通图片保留原始字节；禁漫等乱序图会先在内存里还原，再编码为 PNG，
  /// 这样保存下来的就是正确方向的图片。
  Future<Uint8List> fetchBytes() async {
    final key = ComicImageKey(
      url: url,
      headers: headers,
      scrambleBlocks: scrambleBlocks,
    );
    final raw = await _download(key);
    if (key.scrambleBlocks <= 1) return raw;
    final codec = await ui.instantiateImageCodec(raw);
    try {
      final frame = await codec.getNextFrame();
      try {
        final restored = await descrambleComicImage(
          frame.image,
          key.scrambleBlocks,
        );
        try {
          final data = await restored.toByteData(
            format: ui.ImageByteFormat.png,
          );
          if (data == null) throw Exception('图片编码失败');
          return data.buffer.asUint8List();
        } finally {
          restored.dispose();
        }
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  Future<ui.Codec> _loadCodec(
    ComicImageKey key,
    ImageDecoderCallback decode,
  ) async {
    final bytes = await _download(key);
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer);
  }

  Future<ImageInfo> _loadSingleFrame(
    ComicImageKey key,
    ImageDecoderCallback decode,
  ) async {
    final bytes = await _download(key);
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final codec = await decode(buffer);
    try {
      final frame = await codec.getNextFrame();
      try {
        final scrambled = await descrambleComicImage(
          frame.image,
          key.scrambleBlocks,
        );
        return ImageInfo(image: scrambled);
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }
}

class ComicImageKey {
  ComicImageKey({
    required this.url,
    required Map<String, String> headers,
    required this.scrambleBlocks,
  })  : headers = Map.unmodifiable(headers),
        headerSignature = _signature(headers);

  final String url;
  final Map<String, String> headers;
  final int scrambleBlocks;
  final String headerSignature;

  static String _signature(Map<String, String> headers) {
    final parts = headers.entries
        .map((entry) => '${entry.key.toLowerCase()}=${entry.value}')
        .toList()
      ..sort();
    return parts.join('\n');
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ComicImageKey &&
          other.url == url &&
          other.scrambleBlocks == scrambleBlocks &&
          other.headerSignature == headerSignature;

  @override
  int get hashCode => Object.hash(url, scrambleBlocks, headerSignature);

  @override
  String toString() => 'ComicImageKey($url, blocks=$scrambleBlocks)';
}

/// 按禁漫/Venera 源 modifyImage 的规则还原：纵向分块后首尾倒序。
Future<ui.Image> descrambleComicImage(ui.Image source, int blocks) async {
  if (blocks <= 1) return source.clone();
  final width = source.width;
  final height = source.height;
  final blockSize = height ~/ blocks;
  final remainder = height % blocks;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final paint = ui.Paint()..filterQuality = ui.FilterQuality.none;
  var destY = 0;
  for (var i = blocks - 1; i >= 0; i--) {
    final start = i * blockSize;
    final h = blockSize + (i == blocks - 1 ? remainder : 0);
    if (h <= 0) continue;
    canvas.drawImageRect(
      source,
      ui.Rect.fromLTWH(0, start.toDouble(), width.toDouble(), h.toDouble()),
      ui.Rect.fromLTWH(0, destY.toDouble(), width.toDouble(), h.toDouble()),
      paint,
    );
    destY += h;
  }
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(width, height);
  } finally {
    picture.dispose();
  }
}
