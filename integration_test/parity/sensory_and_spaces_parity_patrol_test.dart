import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';

import '../patrol_app_harness.dart';

/// Black-box sensory theme, Feed/Spaces sub-nav, and reflection composer parity.
void main() {
  patrolTest('parity: sensory theme, Feed ↔ Spaces, reflection composer expand and collapse', (
    $,
  ) async {
    await pumpDevReadOnlyHome($);

    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
    expect($('Vote & Feedback'), findsOneWidget);
    expect(find.bySemanticsIdentifier('active_sensory_theme_sage'), findsOneWidget);

    await $(find.bySemanticsIdentifier('sensory_theme_toggle_button')).tap();
    await $.pumpAndSettle();
    await $(find.bySemanticsIdentifier('sensory_theme_clean')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('active_sensory_theme_clean'), findsOneWidget);

    await $(find.bySemanticsIdentifier('sensory_theme_toggle_button')).tap();
    await $.pumpAndSettle();
    await $(find.bySemanticsIdentifier('sensory_theme_sage')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('active_sensory_theme_sage'), findsOneWidget);

    await $(find.bySemanticsIdentifier('spaces_tab')).tap();
    await $.pumpAndSettle();
    expect($(const Key('belong_spaces_directory_list')), findsOneWidget);
    expect($('General Chat'), findsWidgets);
    expect(find.bySemanticsIdentifier('active_sensory_theme_sage'), findsOneWidget);

    await $(find.bySemanticsIdentifier('feed_tab')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
    expect($('Vote & Feedback'), findsOneWidget);
    expect(find.bySemanticsIdentifier('active_sensory_theme_sage'), findsOneWidget);

    await $(find.bySemanticsIdentifier('reflection_composer')).tap();
    await $.pumpAndSettle();
    expect($(const Key('composer_collapse_button')), findsOneWidget);

    await $(const Key('composer_collapse_button')).tap();
    await $.pumpAndSettle();
    expect($(const Key('composer_expand_button')), findsOneWidget);
    expect(find.bySemanticsIdentifier('reflection_composer'), findsOneWidget);
  });
}