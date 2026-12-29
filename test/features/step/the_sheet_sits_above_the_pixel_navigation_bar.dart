import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/feedback/presentation/belong_feedback_and_voting_sheet.dart';

import 'feedback_sheet_safe_area_world.dart';

/// Usage: the sheet sits above the {48} pixel navigation bar
Future<void> theSheetSitsAboveThePixelNavigationBar(WidgetTester tester, num navigationBar) async {
  final inset = FeedbackSheetSafeAreaWorld.sheetInset(tester);
  expect(inset.padding, EdgeInsets.only(bottom: navigationBar.toDouble()));

  final sheet = tester.getRect(find.byType(BelongFeedbackAndVotingSheet));
  expect(
    FeedbackSheetSafeAreaWorld.phoneSize.height - sheet.bottom,
    greaterThanOrEqualTo(navigationBar.toDouble()),
  );
  expect(find.text('Belong Roadmap & Feedback'), findsOneWidget);
}
