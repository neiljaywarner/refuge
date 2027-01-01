import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Usage: Home and the bottom bar are visible
Future<void> homeAndTheBottomBarAreVisible(WidgetTester tester) async {
  expect(find.byKey(const Key('belong_bottom_nav_bar')), findsOneWidget);
  expect(find.text('Home'), findsOneWidget);
  expect(find.text('Notifications'), findsOneWidget);
  expect(find.text('Messages'), findsOneWidget);
  expect(find.text('Search'), findsOneWidget);
  expect(find.byKey(const Key('home_body')), findsOneWidget);
}
