import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';

import '../patrol_app_harness.dart';

/// Black-box Search and Calm Notification Preferences parity.
///
/// Sign-in shell coverage stays in `.maestro/parity/search_and_notifications_parity.yaml`
/// (signed-in dev account). Opening SimpleAuth here leaves a [SemanticsHandle] active
/// under Patrol teardown on emulator — not worth coupling to Firebase UI in this harness.
void main() {
  patrolTest('parity: search query and notification preferences sheet', ($) async {
    await pumpDevReadOnlyHome($);

    await $(find.bySemanticsIdentifier('bottom_nav_tab_search')).tap();
    await $.pumpAndSettle();
    expect($(const Key('community_search_text_field')), findsOneWidget);

    final searchField = find.byKey(const Key('community_search_text_field'));
    await $.tester.enterText(searchField, 'prayer');
    await $.pumpAndSettle();

    final hasEmptyState = find.text('No matching community posts found.').evaluate().isNotEmpty;
    final hasResultsOutsideField = _hasTextOutsideSearchField(
      $.tester,
      searchField,
      'prayer',
    );
    expect(hasEmptyState || hasResultsOutsideField, isTrue);

    await $.tester.enterText(searchField, '');
    await $.pumpAndSettle();
    expect($(const Key('community_search_text_field')), findsOneWidget);

    await $(find.bySemanticsIdentifier('bottom_nav_tab_notifications')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('notification-preferences-button'), findsOneWidget);

    await $(find.bySemanticsIdentifier('notification-preferences-button')).tap();
    await $.pumpAndSettle();
    expect($('Calm Notification Ethics'), findsOneWidget);
    expect($(const ValueKey('save-notification-preferences-button')), findsOneWidget);
    expect($(const ValueKey('toggle-notifications-switch')), findsOneWidget);

    await $.tester.tapAt(const Offset(20, 60)); // dismiss modal sheet via barrier
    await $.pumpAndSettle();
    expect($('Calm Notification Ethics'), findsNothing);
    expect(find.bySemanticsIdentifier('notification-preferences-button'), findsOneWidget);
  });
}

bool _hasTextOutsideSearchField(
  WidgetTester tester,
  Finder searchField,
  String needle,
) {
  final haystack = needle.toLowerCase();
  final matches = find.textContaining(
    RegExp(RegExp.escape(needle), caseSensitive: false),
    findRichText: true,
  );
  for (final element in matches.evaluate()) {
    final insideField = find
        .ancestor(
          of: find.byElementPredicate((candidate) => candidate == element),
          matching: searchField,
        )
        .evaluate()
        .isNotEmpty;
    if (insideField) {
      continue;
    }
    final widget = element.widget;
    if (widget is Text) {
      final data = (widget.data ?? widget.textSpan?.toPlainText() ?? '').toLowerCase();
      if (data.contains(haystack)) {
        return true;
      }
    } else if (widget is RichText) {
      if (widget.text.toPlainText().toLowerCase().contains(haystack)) {
        return true;
      }
    }
  }
  return false;
}