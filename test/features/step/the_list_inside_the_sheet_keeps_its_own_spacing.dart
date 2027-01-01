import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Usage: the list inside the sheet keeps its own spacing
Future<void> theListInsideTheSheetKeepsItsOwnSpacing(WidgetTester tester) async {
  final list = tester.widget<ListView>(find.byType(ListView).first);
  expect(list.padding, const EdgeInsets.fromLTRB(16, 16, 16, 24));
  expect(find.text('Vote on Features'), findsOneWidget);
}
