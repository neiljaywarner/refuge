import 'package:flutter_test/flutter_test.dart';

import 'feedback_sheet_safe_area_world.dart';

/// Usage: the home screen is shown with a {48} pixel system navigation bar
Future<void> theHomeScreenIsShownWithAPixelSystemNavigationBar(
  WidgetTester tester,
  num systemBar,
) async {
  await FeedbackSheetSafeAreaWorld.showHomeWithSystemBar(tester, systemBar: systemBar.toDouble());
}
