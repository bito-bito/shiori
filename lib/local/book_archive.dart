import 'dart:typed_data';

import 'package:archive/archive.dart';

class BookArchiveEntry {
  const BookArchiveEntry({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

/// 从 `.txt.zip` 里取出可导入的 TXT/EPUB 条目；按 ZIP 内的顺序返回。
List<BookArchiveEntry> extractBooksFromZip(
  String archiveName,
  Uint8List bytes,
) {
  final archive = ZipDecoder().decodeBytes(bytes, verify: true);
  final entries = <BookArchiveEntry>[];
  var total = 0;
  for (final file in archive.files) {
    if (!file.isFile) continue;
    final lower = file.name.toLowerCase();
    if (!lower.endsWith('.txt') && !lower.endsWith('.epub')) continue;
    if (total + file.size > 200 * 1024 * 1024) {
      throw const FormatException('压缩包解压后过大，暂不支持导入');
    }
    final data = file.readBytes();
    if (data == null || data.isEmpty) continue;
    total += data.length;
    final base = file.name
        .replaceAll('\\', '/')
        .split('/')
        .where((e) => e.isNotEmpty)
        .last;
    entries.add(BookArchiveEntry(
      name: base.isEmpty ? archiveName.replaceAll(RegExp(r'\.zip$', caseSensitive: false), '') : base,
      bytes: data,
    ));
  }
  return entries;
}
