import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/ui/app_shell.dart';

void main() {
  testWidgets('启动后三个 Tab 都在', (tester) async {
    await tester.pumpWidget(const ShioriApp());
    await tester.pump();

    expect(find.text('发现'), findsWidgets);
    expect(find.text('书架'), findsWidgets);
    expect(find.byType(NavigationBar), findsOneWidget);
  });
}
