import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:fast_gbk/fast_gbk.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/local/book_parser.dart';

void main() {
  group('TXT 解析', () {
    test('识别作者、章节与正文', () {
      final text = '''
作者：风铃
第一章 起航
正文一
正文二
第二章 继续
正文三
''';
      final book = LocalBookParser.parseTxt(
        '测试书名.txt',
        Uint8List.fromList(utf8.encode(text)),
      );
      expect(book.title, '测试书名');
      expect(book.author, '风铃');
      expect(book.chapters.map((c) => c.title).toList(), ['第一章 起航', '第二章 继续']);
      expect(book.chapters[0].blocks.map((b) => b.text).toList(), ['正文一', '正文二']);
      expect(book.chapters[1].blocks.map((b) => b.text).toList(), ['正文三']);
    });

    test('无空格章节标题也能识别', () {
      final text = '第一章起航\n内容一\n第二章继续\n内容二';
      final book = LocalBookParser.parseTxt(
        '无空格.txt',
        Uint8List.fromList(utf8.encode(text)),
      );
      expect(
        book.chapters.map((c) => c.title).toList(),
        ['第一章起航', '第二章继续'],
      );
    });

    test('GBK 编码也能解码', () {
      final bytes = Uint8List.fromList(gbk.encode('第一章 起航\n中文正文'));
      final book = LocalBookParser.parseTxt('gbk.txt', bytes);
      expect(book.chapters.single.title, '第一章 起航');
      expect(book.chapters.single.blocks.single.text, '中文正文');
    });

    test('没有章节标题时按长度拆分', () {
      final text = List.generate(
        40,
        (i) => '段落$i${'这是用于填充长度的正文内容。' * 8}',
      ).join('\n');
      final book = LocalBookParser.parseTxt(
        '无标题.txt',
        Uint8List.fromList(utf8.encode(text)),
      );
      expect(book.chapters.length, greaterThan(1));
      expect(book.chapters.first.title, '第 1 部分');
      expect(book.chapters, isNotEmpty);
    });

    test('空文件报错', () {
      expect(
        () => LocalBookParser.parseTxt('空.txt', Uint8List(0)),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('EPUB 解析', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('shiori_epub_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('解出目录、封面、正文和插图', () {
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Y9Z1ZkAAAAASUVORK5CYII=',
      );
      final archive = Archive();
      void add(String name, String content) {
        final data = utf8.encode(content);
        archive.addFile(ArchiveFile(name, data.length, data));
      }

      add('mimetype', 'application/epub+zip');
      add('META-INF/container.xml', '''
<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>
''');
      add('OEBPS/content.opf', '''
<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="bookid">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>测试之书</dc:title>
    <dc:creator>测试作者</dc:creator>
    <dc:description>一段 &lt;b&gt;简介&lt;/b&gt;</dc:description>
  </metadata>
  <manifest>
    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
    <item id="ch1" href="Text/ch1.xhtml" media-type="application/xhtml+xml"/>
    <item id="ch2" href="Text/ch2.xhtml" media-type="application/xhtml+xml"/>
    <item id="cover" href="Images/pic.png" media-type="image/png" properties="cover-image"/>
  </manifest>
  <spine toc="ncx">
    <itemref idref="ch1"/>
    <itemref idref="ch2"/>
  </spine>
</package>
''');
      add('OEBPS/toc.ncx', '''
<?xml version="1.0" encoding="UTF-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
  <head><meta name="dtb:uid" content="test"/></head>
  <docTitle><text>测试之书</text></docTitle>
  <navMap>
    <navPoint id="n1" playOrder="1">
      <navLabel><text>第一章 起航</text></navLabel>
      <content src="Text/ch1.xhtml"/>
    </navPoint>
    <navPoint id="n2" playOrder="2">
      <navLabel><text>第二章 继续</text></navLabel>
      <content src="Text/ch2.xhtml"/>
    </navPoint>
  </navMap>
</ncx>
''');
      add('OEBPS/Text/ch1.xhtml', '''
<html xmlns="http://www.w3.org/1999/xhtml">
  <head><title>第一章</title></head>
  <body>
    <h1>起航</h1>
    <p>第一段。</p>
    <p>第二段。</p>
    <img src="../Images/pic.png"/>
    <p>第三段。</p>
  </body>
</html>
''');
      add('OEBPS/Text/ch2.xhtml', '''
<html xmlns="http://www.w3.org/1999/xhtml">
  <head><title>第二章</title></head>
  <body>
    <h1>继续</h1>
    <p>后续内容。</p>
  </body>
</html>
''');
      archive.addFile(ArchiveFile('OEBPS/Images/pic.png', png.length, png));

      final zip = Uint8List.fromList(
        ZipEncoder().encode(archive),
      );
      final assetDir = '${tempDir.path}/book';
      final book = LocalBookParser.parseEpub(
        '测试.epub',
        zip,
        assetDir: assetDir,
      );

      expect(book.title, '测试之书');
      expect(book.author, '测试作者');
      expect(book.description, '一段 简介');
      expect(book.chapters.map((c) => c.title).toList(), ['第一章 起航', '第二章 继续']);
      expect(book.chapters.first.blocks.any((b) => b.text == '第一段。'), isTrue);
      expect(
        book.chapters.first.blocks.any(
          (b) => b.type == 'img' && File(b.url!).existsSync(),
        ),
        isTrue,
      );
      expect(book.coverPath, isNotNull);
      expect(File(book.coverPath!).existsSync(), isTrue);
    });
  });
}
