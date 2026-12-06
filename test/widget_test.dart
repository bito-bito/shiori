import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/main.dart';

void main() {
  testWidgets('M0 外壳能渲染', (tester) async {
    await tester.pumpWidget(const ShioriApp());
    expect(find.text('栞'), findsOneWidget);
    expect(find.text('M0 验收清单'), findsOneWidget);
  });
}
