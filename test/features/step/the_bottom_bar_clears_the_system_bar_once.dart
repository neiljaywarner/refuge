import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Usage: the bottom bar clears the system bar once
Future<void> theBottomBarClearsTheSystemBarOnce(WidgetTester tester) async {
  final navInset = tester.widget<Padding>(
    find
        .descendant(
          of: find.byKey(const Key('belong_bottom_nav_bar')),
          matching: find.byType(Padding),
        )
        .first,
  );
  expect(navInset.padding, const EdgeInsets.only(bottom: 48));
  expect(find.text('Home'), findsOneWidget);
}
