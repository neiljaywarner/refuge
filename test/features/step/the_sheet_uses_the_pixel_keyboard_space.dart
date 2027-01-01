import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'feedback_sheet_safe_area_world.dart';

/// Usage: the sheet uses the {300} pixel keyboard space
Future<void> theSheetUsesThePixelKeyboardSpace(WidgetTester tester, num keyboard) async {
  final inset = FeedbackSheetSafeAreaWorld.sheetInset(tester);
  expect(inset.padding, EdgeInsets.only(bottom: keyboard.toDouble()));
  expect(find.text('Belong Roadmap & Feedback'), findsOneWidget);
  expect(find.byKey(const Key('tab_feature_voting')), findsOneWidget);
}
