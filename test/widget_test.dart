import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import '../lib/main.dart';

void main() {
  testWidgets('Purr Pals app widget can be created',
      (WidgetTester tester) async {
    await tester.pumpWidget(const PurrPalsApp());

    expect(find.byType(PurrPalsApp), findsOneWidget);
  });
}
