import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';
import 'package:refuge4serverpod/src/features/profile/domain/member_profile.dart';

import '../patrol_app_harness.dart';

/// Slice 4 black-box parity: publish/cleanup, profile edit, large text, delete-account cancel.
///
/// Sign-in shell coverage stays in the matching Maestro YAML files. Opening the
/// sign-in wall here leaves a SemanticsHandle active under Patrol teardown.
const _parityReflection = 'Parity slice four quiet thought';

void main() {
  patrolTest('parity: publish a reflection and delete own post cleanup', ($) async {
    await pumpDevReadOnlyHome($);

    await _expectHomeChrome($);
    await _deleteParityReflectionIfPresent($);

    await _openComposer($);
    await $.tester.enterText(find.byKey(const Key('reflection_composer_input')), _parityReflection);
    await $.pumpAndSettle();
    // On a Pixel the IME covers Publish. Dismiss it, then scroll the button
    // into the hit-testable area before tapping.
    await _dismissIme($);
    await $.tester.ensureVisible(find.bySemanticsIdentifier('publish_reflection_button'));
    await $.pumpAndSettle();
    await $(find.bySemanticsIdentifier('publish_reflection_button')).tap();
    await $.pumpAndSettle();

    expect($(_parityReflection), findsWidgets);
    await _revealParityDeleteButton($);
    expect(_parityDeleteButton(), findsOneWidget);

    await $(_parityDeleteButton()).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('delete_own_reflection_dialog'), findsOneWidget);
    await $(find.bySemanticsIdentifier('delete_own_reflection_cancel_button')).tap();
    await $.pumpAndSettle();
    expect($(_parityReflection), findsWidgets);

    await $(_parityDeleteButton()).tap();
    await $.pumpAndSettle();
    await $(find.bySemanticsIdentifier('delete_own_reflection_confirm_button')).tap();
    await $.pumpAndSettle();
    expect($(_parityReflection), findsNothing);
    await _expectHomeChrome($);
  });

  patrolTest('parity: profile edit fields and avatar picker cancel', ($) async {
    // Guest home shows Sign In, not the avatar. Use the same signed-in
    // override as the delete-account cancel test so the avatar is present
    // without opening the sign-in wall.
    await pumpDevReadOnlyHome(
      $,
      extraOverrides: [memberProfileProvider.overrideWith(_SignedInParityProfile.new)],
    );

    await $(find.bySemanticsIdentifier('profile_avatar_button')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('member_profile_dialog'), findsOneWidget);
    expect(find.bySemanticsIdentifier('profile_display_name_field'), findsOneWidget);
    expect(find.bySemanticsIdentifier('profile_bio_field'), findsOneWidget);
    await _revealProfileControl($, 'edit_avatar_button');
    await _revealProfileControl($, 'profile_save_button');
    await _revealProfileControl($, 'profile_cancel_button');

    await _revealProfileControl($, 'edit_avatar_button');
    await $(find.bySemanticsIdentifier('edit_avatar_button')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('avatar_picker_sheet'), findsOneWidget);
    expect(find.bySemanticsIdentifier('avatar_source_camera'), findsOneWidget);
    expect(find.bySemanticsIdentifier('avatar_source_gallery'), findsOneWidget);

    await $(find.bySemanticsIdentifier('avatar_picker_close_button')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('avatar_picker_sheet'), findsNothing);
    expect(find.bySemanticsIdentifier('member_profile_dialog'), findsOneWidget);

    await _revealProfileControl($, 'profile_cancel_button');
    await $(find.bySemanticsIdentifier('profile_cancel_button')).tap();
    await $.pumpAndSettle();
    await _expectHomeChrome($);
  });

  patrolTest('parity: large text and sensory comfort restore defaults', ($) async {
    await pumpDevReadOnlyHome($);

    await _openAbout($);
    expect(find.bySemanticsIdentifier('about_belong_dialog'), findsOneWidget);
    expect(find.bySemanticsIdentifier('about_high_contrast_switch'), findsOneWidget);

    await $.tester.ensureVisible(find.bySemanticsIdentifier('sensory_font_scale_clarity'));
    await $.pumpAndSettle();
    await $(find.bySemanticsIdentifier('sensory_font_scale_clarity')).tap();
    await $.pumpAndSettle();

    expect(find.bySemanticsIdentifier('large_font_open_drawer_button'), findsOneWidget);
    expect(find.bySemanticsIdentifier('large_font_share_thought_button'), findsOneWidget);
    expect(find.bySemanticsIdentifier('bottom_nav_tab_home'), findsOneWidget);
    expect(find.bySemanticsIdentifier('home_high_contrast_toggle_button'), findsOneWidget);

    await $(find.bySemanticsIdentifier('home_high_contrast_toggle_button')).tap();
    await $.pumpAndSettle();
    await $(find.bySemanticsIdentifier('home_high_contrast_toggle_button')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('large_font_share_thought_button'), findsOneWidget);

    await $(find.bySemanticsIdentifier('large_font_open_drawer_button')).tap();
    await $.pumpAndSettle();
    await $(find.bySemanticsIdentifier('banner_learn_more_button')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('about_belong_dialog'), findsOneWidget);
    await $.tester.ensureVisible(find.bySemanticsIdentifier('about_sensory_theme_sage'));
    await $.pumpAndSettle();
    await $(find.bySemanticsIdentifier('about_sensory_theme_sage')).tap();
    await $.pumpAndSettle();

    await _openAbout($);
    await $.tester.ensureVisible(find.bySemanticsIdentifier('sensory_font_scale_standard'));
    await $.pumpAndSettle();
    await $(find.bySemanticsIdentifier('sensory_font_scale_standard')).tap();
    await $.pumpAndSettle();

    // Standard keeps the operating-system text scale. When the large-font
    // layout remains, feed_tab lives only in the closed drawer.
    await _expectHomeChrome($);
  });

  patrolTest('parity: delete account confirmation cancel and return', ($) async {
    await pumpDevReadOnlyHome(
      $,
      extraOverrides: [memberProfileProvider.overrideWith(_SignedInParityProfile.new)],
    );

    await $(find.bySemanticsIdentifier('profile_avatar_button')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('member_profile_dialog'), findsOneWidget);

    await $.tester.scrollUntilVisible(
      find.bySemanticsIdentifier('delete_my_account_button'),
      240,
      scrollable: find.byType(Scrollable).last,
    );
    await $.pumpAndSettle();
    await $(find.bySemanticsIdentifier('delete_my_account_button')).tap();
    await $.pumpAndSettle();

    expect(find.bySemanticsIdentifier('delete_my_account_dialog'), findsOneWidget);
    expect(find.bySemanticsIdentifier('delete_my_account_confirm_field'), findsOneWidget);
    expect($('Type DELETE to confirm'), findsWidgets);
    expect(find.bySemanticsIdentifier('delete_my_account_cancel_button'), findsOneWidget);

    await $(find.bySemanticsIdentifier('delete_my_account_cancel_button')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('delete_my_account_dialog'), findsNothing);
    expect(find.bySemanticsIdentifier('member_profile_dialog'), findsOneWidget);

    await _revealProfileControl($, 'profile_cancel_button');
    await $(find.bySemanticsIdentifier('profile_cancel_button')).tap();
    await $.pumpAndSettle();
    await _expectHomeChrome($);
  });
}

class _SignedInParityProfile extends MemberProfileNotifier {
  @override
  MemberProfile build() => const MemberProfile(
    displayName: 'Fellow Member',
    email: 'tester@example.com',
    bio: 'Exploring Belong on the Spectrum',
    comfortBadges: ['Literal communication appreciated'],
    isSignedIn: true,
    userId: 'slice4-parity-member',
    authMethod: 'email',
  );
}

Finder _parityDeleteButton() => find.bySemanticsLabel('Delete my reflection: $_parityReflection');

bool _largeFontHome() =>
    find.bySemanticsIdentifier('large_font_open_drawer_button').evaluate().isNotEmpty;

Future<void> _dismissIme(PatrolIntegrationTester $) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
  await $.pump();
}

Future<void> _expectHomeChrome(PatrolIntegrationTester $) async {
  if (_largeFontHome()) {
    await $(find.bySemanticsIdentifier('large_font_open_drawer_button')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
    await $(find.bySemanticsIdentifier('feed_tab')).tap();
    await $.pumpAndSettle();
    return;
  }
  expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
  expect($('Vote & Feedback'), findsOneWidget);
}

Future<void> _openComposer(PatrolIntegrationTester $) async {
  if (find.bySemanticsIdentifier('large_font_share_thought_button').evaluate().isNotEmpty) {
    await $(find.bySemanticsIdentifier('large_font_share_thought_button')).tap();
  } else {
    expect(find.bySemanticsIdentifier('reflection_composer'), findsOneWidget);
    await $(find.bySemanticsIdentifier('reflection_composer')).tap();
  }
  await $.pumpAndSettle();
}

Future<void> _openAbout(PatrolIntegrationTester $) async {
  if (_largeFontHome()) {
    await $(find.bySemanticsIdentifier('large_font_open_drawer_button')).tap();
    await $.pumpAndSettle();
    await $(find.bySemanticsIdentifier('banner_learn_more_button')).tap();
    await $.pumpAndSettle();
    return;
  }
  expect(find.bySemanticsIdentifier('about_belong_info_button'), findsOneWidget);
  await $(find.bySemanticsIdentifier('about_belong_info_button')).tap();
  await $.pumpAndSettle();
}

Future<void> _revealProfileControl(PatrolIntegrationTester $, String identifier) async {
  await $.tester.scrollUntilVisible(
    find.bySemanticsIdentifier(identifier),
    240,
    scrollable: find.byType(Scrollable).last,
  );
  await $.pumpAndSettle();
  expect(find.bySemanticsIdentifier(identifier), findsOneWidget);
}

Future<void> _revealParityDeleteButton(PatrolIntegrationTester $) async {
  for (var i = 0; i < 8 && _parityDeleteButton().evaluate().isEmpty; i++) {
    await $.tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
    await $.pumpAndSettle();
  }
}

Future<void> _deleteParityReflectionIfPresent(PatrolIntegrationTester $) async {
  await _revealParityDeleteButton($);
  if (_parityDeleteButton().evaluate().isEmpty) return;
  await $(_parityDeleteButton()).tap();
  await $.pumpAndSettle();
  await $(find.bySemanticsIdentifier('delete_own_reflection_confirm_button')).tap();
  await $.pumpAndSettle();
}
