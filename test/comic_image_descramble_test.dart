import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/ui/widgets/comic_image_provider.dart';

Future<ui.Image> _rowsImage(List<ui.Color> colors) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  for (var i = 0; i < colors.length; i++) {
    canvas.drawRect(
      ui.Rect.fromLTWH(0, i.toDouble(), 1, 1),
      ui.Paint()..color = colors[i],
    );
  }
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(1, colors.length);
  } finally {
    picture.dispose();
  }
}

Future<List<List<int>>> _readRows(ui.Image image) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final bytes = data!.buffer.asUint8List();
  final rows = <List<int>>[];
  for (var y = 0; y < image.height; y++) {
    final offset = y * 4;
    rows.add([
      bytes[offset],
      bytes[offset + 1],
      bytes[offset + 2],
      bytes[offset + 3],
    ]);
  }
  return rows;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('漫画图片按源规则还原纵向分块倒序', (tester) async {
    await tester.runAsync(() async {
      const colors = [
        ui.Color(0xFFFF0000),
        ui.Color(0xFF00FF00),
        ui.Color(0xFF0000FF),
        ui.Color(0xFFFFFF00),
      ];
      final source = await _rowsImage(colors);
      final sourceRows = await _readRows(source);
      final output = await descrambleComicImage(source, 2);
      final rows = await _readRows(output);

      // 4 行分 2 块：原块 [0,1] [2,3] → 倒序 [2,3] [0,1]。
      expect(rows[0], sourceRows[2]);
      expect(rows[1], sourceRows[3]);
      expect(rows[2], sourceRows[0]);
      expect(rows[3], sourceRows[1]);

      source.dispose();
      output.dispose();
    });
  });

  testWidgets('分块不能被整除时余数留在最后一块', (tester) async {
    await tester.runAsync(() async {
      const colors = [
        ui.Color(0xFFFF0000),
        ui.Color(0xFF00FF00),
        ui.Color(0xFF0000FF),
        ui.Color(0xFFFFFF00),
        ui.Color(0xFF00FFFF),
      ];
      final source = await _rowsImage(colors);
      final sourceRows = await _readRows(source);
      final output = await descrambleComicImage(source, 3);
      final rows = await _readRows(output);

      // 5 行分 3 块：块大小 [1,1,3] → 倒序 [2,3,4] [1] [0]。
      expect(rows[0], sourceRows[2]);
      expect(rows[1], sourceRows[3]);
      expect(rows[2], sourceRows[4]);
      expect(rows[3], sourceRows[1]);
      expect(rows[4], sourceRows[0]);

      source.dispose();
      output.dispose();
    });
  });
}
