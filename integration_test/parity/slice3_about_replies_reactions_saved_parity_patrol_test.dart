import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';

import '../patrol_app_harness.dart';

Future<void> pumpParityHome(PatrolIntegrationTester $) =>
    pumpDevReadOnlyHome($);

/// Black-box Slice 3 parity: About Belong, Discussion & Replies, care reactions
/// (who reacted), and Saved for Later. Selectors are user-visible copy,
/// tooltips, and published semantics ids only.
///
/// Verified on emulator-5558 (Android) 2026-12-18.
void main() {
  patrolTest('parity: About Belong dialog open, read, close', ($) async {
    await pumpParityHome($);
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);

    await $(find.bySemanticsIdentifier('about_belong_info_button')).tap();
    await $.pumpAndSettle();
    expect(
      find.textContaining('About Belong on the Spectrum:'),
      findsOneWidget,
    );
    expect(find.textContaining('Sensory Theme Palettes:'), findsOneWidget);

    await $(find.text('Close')).scrollTo();
    await $(find.text('Close')).tap();
    await $.pumpAndSettle();
    expect(find.textContaining('About Belong on the Spectrum:'), findsNothing);
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
  });

  patrolTest('parity: open Discussion and Replies sheet and close it', (
    $,
  ) async {
    await pumpParityHome($);

    final discussionButton = find.textContaining(
      RegExp(r'^(\d+ Repl(y|ies)|Reply)$'),
    );
    await $(discussionButton).scrollTo();
    await $(discussionButton.first).tap();
    await $.pumpAndSettle();

    expect($('Discussion & Replies'), findsOneWidget);
    expect(find.byTooltip('Close discussion'), findsOneWidget);
    expect(
      find.textContaining('Share an unhurried, gentle thought'),
      findsOneWidget,
    );

    await $(find.byTooltip('Close discussion')).tap();
    await $.pumpAndSettle();
    expect($('Discussion & Replies'), findsNothing);
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
  });

  patrolTest('parity: care reactions long-press Praying shows who reacted', (
    $,
  ) async {
    await pumpParityHome($);

    final praying = find.textContaining(RegExp(r'^\d+ Praying$'));
    await $(praying).scrollTo();
    expect(find.textContaining(RegExp(r'^\d+ Support$')), findsWidgets);

    // Long-press is read-only; a plain tap would add or remove a reaction.
    await $.tester.longPress(praying.first);
    await $.pumpAndSettle();
    expect($('Care Affirmations'), findsOneWidget);

    await $(find.byTooltip('Close')).tap();
    await $.pumpAndSettle();
    expect($('Care Affirmations'), findsNothing);
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
  });

  patrolTest('parity: Saved for Later bookmark, view, and remove', ($) async {
    await pumpParityHome($);

    final save = find.byTooltip('Save for Later (Private)');
    final remove = find.byTooltip('Remove from Saved');

    // If the first visible reflection is already saved, unsave it first so the
    // save path below is exercised; the test then restores the original state.
    if (save.evaluate().isEmpty && remove.evaluate().isNotEmpty) {
      await $(remove.first).tap();
      await $.pumpAndSettle();
    }
    await $(save).scrollTo();
    await $(save.first).tap();
    await $.pumpAndSettle();
    expect(
      find.textContaining('Saved to your private Saved for Later space.'),
      findsOneWidget,
    );

    await $(find.text('View Saved')).tap();
    await $.pumpAndSettle();
    expect(find.textContaining('Saved from'), findsWidgets);
    expect(find.textContaining('No saved reflections yet'), findsNothing);

    // Restore: remove the bookmark this test added.
    // Note: removing inside Saved for Later unmounts the ReflectionCard
    // immediately before its SnackBar can fire (context.mounted == false),
    // so assert the card actually disappears (count drops or empty state).
    await $(remove).scrollTo();
    final beforeRemoveCount = remove.evaluate().length;
    await $(remove.first).tap();
    await $.pumpAndSettle();
    expect(
      remove.evaluate().length < beforeRemoveCount ||
          find.textContaining('No saved reflections yet').evaluate().isNotEmpty,
      isTrue,
      reason: 'Expected bookmark removal to remove the saved card',
    );
  });
}
