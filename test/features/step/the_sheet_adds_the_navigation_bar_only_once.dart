import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'feedback_sheet_safe_area_world.dart';

/// Usage: the sheet adds the navigation bar only once
Future<void> theSheetAddsTheNavigationBarOnlyOnce(WidgetTester tester) async {
  final inset = FeedbackSheetSafeAreaWorld.sheetInset(tester);
  expect(inset.padding, const EdgeInsets.only(bottom: 48));
  expect(find.text('Belong Roadmap & Feedback'), findsOneWidget);
  expect(find.text('Vote on Features'), findsOneWidget);
}
