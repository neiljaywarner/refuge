import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';

import '../patrol_app_harness.dart';

/// Black-box bottom-nav parity (Belong V1 mirror for RefugeSemantics v1).
///
/// Uses user-visible semantics identifiers and labels only — no repository or
/// provider overrides beyond the shared read-only Patrol harness.
void main() {
  patrolTest('parity: bottom nav Home → Notifications → Messages → Search', ($) async {
    await pumpDevReadOnlyHome($);

    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
    expect($('Vote & Feedback'), findsOneWidget);

    await $(find.bySemanticsIdentifier('bottom_nav_tab_notifications')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('notification-preferences-button'), findsOneWidget);

    await $(find.bySemanticsIdentifier('bottom_nav_tab_messages')).tap();
    await $.pumpAndSettle();
    expect($('Direct Messages'), findsWidgets);

    await $(find.bySemanticsIdentifier('bottom_nav_tab_search')).tap();
    await $.pumpAndSettle();
    expect($(const Key('community_search_text_field')), findsOneWidget);

    await $(find.bySemanticsIdentifier('bottom_nav_tab_home')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
    expect($('Vote & Feedback'), findsOneWidget);
  });
}