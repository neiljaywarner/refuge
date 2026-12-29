import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';

import '../patrol_app_harness.dart';

/// Black-box Slice 5 parity: Events / Bema weekly, group-call pre-join cancel,
/// and composer media edge cases. Selectors are Semantics identifiers and
/// user-visible copy only.
void main() {
  patrolTest('parity: events Coming Soon placeholder, weekly study, return to feed', ($) async {
    await pumpDevReadOnlyHome($);
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);

    await $(find.bySemanticsIdentifier('spaces_tab')).tap();
    await $.pumpAndSettle();
    await $(find.bySemanticsIdentifier('space_tile_actually_autistic_events')).scrollTo();
    await $(find.bySemanticsIdentifier('space_tile_actually_autistic_events')).tap();
    await $.pumpAndSettle();

    expect(find.bySemanticsIdentifier('coming_soon_view'), findsOneWidget);
    expect($('Coming Soon'), findsOneWidget);
    expect($('Upcoming sensory-friendly meetups & gatherings'), findsOneWidget);
    expect($('Tracked on GitHub Roadmap • Issue #28'), findsOneWidget);
    expect($('Actually Autistic Weekly Online Fellowship'), findsNothing);
    expect($('Sensory-Friendly Board Game Night'), findsNothing);
    expect($('RSVP'), findsNothing);
    expect(find.bySemanticsIdentifier('actually_autistic_events_view'), findsNothing);
    expect(find.bySemanticsIdentifier('event_card_event-weekly-online'), findsNothing);

    await $(find.byKey(const Key('coming_soon_back_to_spaces'))).tap();
    await $.pumpAndSettle();

    await $(find.bySemanticsIdentifier('space_tile_study')).scrollTo();
    await $(find.bySemanticsIdentifier('space_tile_study')).tap();
    await $.pumpAndSettle();
    expect($('Weekly Study'), findsWidgets);

    await $(find.bySemanticsIdentifier('feed_tab')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
    expect($('Vote & Feedback'), findsOneWidget);
  });

  patrolTest('parity: group call pre-join cancel without starting a live call', ($) async {
    await pumpDevReadOnlyHome($);
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);

    var exercised = await _cancelVisibleJoinEntry($);
    if (!exercised) {
      await $(find.bySemanticsIdentifier('spaces_tab')).tap();
      await $.pumpAndSettle();
      await $(find.bySemanticsIdentifier('space_tile_study')).scrollTo();
      await $(find.bySemanticsIdentifier('space_tile_study')).tap();
      await $.pumpAndSettle();
      exercised = await _cancelVisibleJoinEntry($);
    }

    if (!exercised) {
      markTestSkipped(
        'Join call is hidden on this guest Patrol harness. Home join requires a '
        'signed-in preview build, and Weekly Study may omit the Bema card.',
      );
      return;
    }

    expect(find.bySemanticsIdentifier('group_call_leave_button'), findsNothing);
    await $(find.bySemanticsIdentifier('feed_tab')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
    expect($('Vote & Feedback'), findsOneWidget);
  });

  patrolTest('parity: composer media attach, unsupported URL, and cancel', ($) async {
    await pumpDevReadOnlyHome($);
    expect(find.bySemanticsIdentifier('reflection_composer'), findsOneWidget);

    await $(find.bySemanticsIdentifier('composer_add_meme_button')).tap();
    await $.pumpAndSettle();
    expect($('Attach media'), findsOneWidget);

    await $(find.bySemanticsIdentifier('attach_media_more')).tap();
    await $.pumpAndSettle();
    await $(find.bySemanticsIdentifier('attach_media_photo')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('meme_upload_gallery_button'), findsOneWidget);
    expect(find.bySemanticsIdentifier('meme_upload_camera_button'), findsOneWidget);

    await $(find.bySemanticsIdentifier('attach_media_link')).tap();
    await $.pumpAndSettle();
    await $.tester.enterText(find.bySemanticsIdentifier('meme_url_input'), 'javascript:alert(1)');
    await $.pumpAndSettle();
    await _dismissIme($);
    await $.pumpAndSettle();
    await $(find.bySemanticsIdentifier('attach_custom_meme_button')).scrollTo();
    await $(find.bySemanticsIdentifier('attach_custom_meme_button')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('attach_media_unsupported_url'), findsOneWidget);

    await $(find.bySemanticsIdentifier('meme_gallery_close_button')).tap();
    await $.pumpAndSettle();
    expect($('Attach media'), findsNothing);
    expect(find.textContaining('Attached:'), findsNothing);
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
  });
}

Future<void> _dismissIme(PatrolIntegrationTester $) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
  await $.pump();
}

Future<bool> _cancelVisibleJoinEntry(PatrolIntegrationTester $) async {
  final previewJoin = find.bySemanticsIdentifier('preview_join_call_button');
  final bannerJoin = find.bySemanticsIdentifier('group_call_join_button');
  final bemaJoin = find.bySemanticsIdentifier('bema_weekly_join_call');

  if (previewJoin.evaluate().isNotEmpty) {
    await $(previewJoin).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('preview_join_call_sheet'), findsOneWidget);
    expect(find.bySemanticsIdentifier('preview_join_call_muted_status'), findsOneWidget);
    expect(find.bySemanticsIdentifier('preview_join_call_camera_status'), findsOneWidget);
    await $(find.bySemanticsIdentifier('preview_join_call_cancel_button')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('preview_join_call_sheet'), findsNothing);
    return true;
  }
  if (bannerJoin.evaluate().isNotEmpty) {
    await $(bannerJoin).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('group_call_lobby'), findsOneWidget);
    expect(find.textContaining('microphone and camera off'), findsWidgets);
    await $(find.bySemanticsIdentifier('group_call_lobby_back_button')).tap();
    await $.pumpAndSettle();
    return true;
  }
  if (bemaJoin.evaluate().isNotEmpty) {
    await $(bemaJoin).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('group_call_lobby'), findsOneWidget);
    await $(find.bySemanticsIdentifier('group_call_lobby_back_button')).tap();
    await $.pumpAndSettle();
    return true;
  }
  return false;
}
