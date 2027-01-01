import 'package:flutter_test/flutter_test.dart';

import 'feedback_sheet_safe_area_world.dart';

/// Usage: a member opens Vote on Features with bottom padding {0}, view padding {48}, and keyboard {0}
Future<void> aMemberOpensVoteOnFeaturesWithBottomPaddingViewPaddingAndKeyboard(
  WidgetTester tester,
  num paddingBottom,
  num viewPaddingBottom,
  num keyboard,
) async {
  await FeedbackSheetSafeAreaWorld.openVotingSheet(
    tester,
    paddingBottom: paddingBottom.toDouble(),
    viewPaddingBottom: viewPaddingBottom.toDouble(),
    viewInsetsBottom: keyboard.toDouble(),
  );
}
