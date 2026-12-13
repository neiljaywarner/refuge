import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';

import '../patrol_app_harness.dart';

/// Black-box Search, Calm Notification Preferences, and Sign-In shell parity.
void main() {
  patrolTest('parity: search query, notification preferences sheet, sign-in entry', ($) async {
    await pumpDevReadOnlyHome($);

    await $(find.bySemanticsIdentifier('bottom_nav_tab_search')).tap();
    await $.pumpAndSettle();
    expect($(const Key('community_search_text_field')), findsOneWidget);

    final searchField = find.byKey(const Key('community_search_text_field'));
    await $.tester.enterText(searchField, 'prayer');
    await $.pumpAndSettle();
    final hasEmptyState = find.text('No matching community posts found.').evaluate().isNotEmpty;
    final hasResults = find.textContaining('prayer', findRichText: true).evaluate().isNotEmpty;
    expect(hasEmptyState || hasResults, isTrue);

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

    await $.native.pressBack();
    await $.pumpAndSettle();
    expect($('Calm Notification Ethics'), findsNothing);
    expect(find.bySemanticsIdentifier('notification-preferences-button'), findsOneWidget);

    await $(find.bySemanticsIdentifier('bottom_nav_tab_home')).tap();
    await $.pumpAndSettle();
    expect($(const Key('home_top_bar_sign_in_button')), findsOneWidget);

    await $(const Key('home_top_bar_sign_in_button')).tap();
    await $.pumpAndSettle();
    expect($('Sign In to Belong'), findsOneWidget);

    final back = find.byType(BackButton);
    if (back.evaluate().isNotEmpty) {
      await $.tester.tap(back);
    } else {
      await $.native.pressBack();
    }
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
  });
}