import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/feedback/presentation/belong_feedback_and_voting_sheet.dart';

/// Usage: the Vote on Features sheet is visible
Future<void> theVoteOnFeaturesSheetIsVisible(WidgetTester tester) async {
  expect(find.byType(BelongFeedbackAndVotingSheet), findsOneWidget);
  expect(find.text('Belong Roadmap & Feedback'), findsOneWidget);
  expect(find.byKey(const Key('tab_feature_voting')), findsOneWidget);
  expect(find.text('Vote on Features'), findsOneWidget);
  expect(find.text('Actually Autistic Events Calendar'), findsOneWidget);
  expect(find.byKey(const Key('vote_button_planned-autistic-events')), findsOneWidget);
  expect(find.byKey(const Key('close_feedback_sheet_button')), findsOneWidget);
}
