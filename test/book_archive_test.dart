import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/local/book_archive.dart';

void main() {
  test('解压 txt.zip 中的 TXT 条目并忽略非书籍文件', () {
    final a = Uint8List.fromList(utf8.encode('第一卷正文'));
    final b = Uint8List.fromList(utf8.encode('第二卷正文'));
    final note = Uint8List.fromList(utf8.encode('readme'));
    final archive = Archive()
      ..addFile(ArchiveFile('chapter1.txt', a.length, a))
      ..addFile(ArchiveFile('chapter2.txt', b.length, b))
      ..addFile(ArchiveFile('readme.md', note.length, note));
    final encoded = ZipEncoder().encode(archive);
    final entries =
        extractBooksFromZip('test.txt.zip', Uint8List.fromList(encoded));
    expect(entries.map((e) => e.name).toList(), ['chapter1.txt', 'chapter2.txt']);
    expect(utf8.decode(entries.first.bytes), '第一卷正文');
  });
}
