import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Usage: the page body does not add a second gap
Future<void> thePageBodyDoesNotAddASecondGap(WidgetTester tester) async {
  final bodySafeArea = tester.widget<Padding>(
    find.descendant(of: find.byType(SafeArea), matching: find.byType(Padding)).first,
  );
  expect((bodySafeArea.padding as EdgeInsets).bottom, 0);
  expect(find.byKey(const Key('home_body')), findsOneWidget);
}
