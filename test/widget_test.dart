import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:videogeneration/main.dart';

void main() {
  testWidgets('Face swap create page loads', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1200));

    expect(find.textContaining('Source video'), findsWidgets);
    expect(find.text('Choose video'), findsOneWidget);

    final scroll = find.descendant(
      of: find.byType(CustomScrollView),
      matching: find.byType(Scrollable),
    );
    await tester.drag(scroll, const Offset(0, -480));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.textContaining('Source image'), findsWidgets);
    expect(find.text('Choose image'), findsOneWidget);
  });
}
