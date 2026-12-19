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

    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
    expect(find.bySemanticsIdentifier('reflection_composer'), findsOneWidget);

    await _deleteParityReflectionIfPresent($);

    await $(find.bySemanticsIdentifier('reflection_composer')).tap();
    await $.pumpAndSettle();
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
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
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
    expect(find.bySemanticsIdentifier('profile_save_button'), findsOneWidget);
    expect(find.bySemanticsIdentifier('profile_cancel_button'), findsOneWidget);
    expect(find.bySemanticsIdentifier('edit_avatar_button'), findsOneWidget);

    await $(find.bySemanticsIdentifier('edit_avatar_button')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('avatar_picker_sheet'), findsOneWidget);
    expect(find.bySemanticsIdentifier('avatar_source_camera'), findsOneWidget);
    expect(find.bySemanticsIdentifier('avatar_source_gallery'), findsOneWidget);

    await $(find.bySemanticsIdentifier('avatar_picker_close_button')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('avatar_picker_sheet'), findsNothing);
    expect(find.bySemanticsIdentifier('member_profile_dialog'), findsOneWidget);

    await $(find.bySemanticsIdentifier('profile_cancel_button')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
    expect($('Vote & Feedback'), findsOneWidget);
  });

  patrolTest('parity: large text and sensory comfort restore defaults', ($) async {
    await pumpDevReadOnlyHome($);

    expect(find.bySemanticsIdentifier('about_belong_info_button'), findsOneWidget);
    await $(find.bySemanticsIdentifier('about_belong_info_button')).tap();
    await $.pumpAndSettle();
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

    if (find.bySemanticsIdentifier('large_font_open_drawer_button').evaluate().isNotEmpty) {
      await $(find.bySemanticsIdentifier('large_font_open_drawer_button')).tap();
      await $.pumpAndSettle();
      await $(find.bySemanticsIdentifier('banner_learn_more_button')).tap();
      await $.pumpAndSettle();
    } else {
      await $(find.bySemanticsIdentifier('about_belong_info_button')).tap();
      await $.pumpAndSettle();
    }
    await $.tester.ensureVisible(find.bySemanticsIdentifier('sensory_font_scale_standard'));
    await $.pumpAndSettle();
    await $(find.bySemanticsIdentifier('sensory_font_scale_standard')).tap();
    await $.pumpAndSettle();

    // Standard keeps the operating-system text scale. When the large-font
    // layout remains, feed_tab lives only in the closed drawer.
    if (find.bySemanticsIdentifier('large_font_open_drawer_button').evaluate().isNotEmpty) {
      await $(find.bySemanticsIdentifier('large_font_open_drawer_button')).tap();
      await $.pumpAndSettle();
      expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
    } else {
      expect(find.bySemanticsIdentifier('about_belong_info_button'), findsOneWidget);
      expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
      expect($('Vote & Feedback'), findsOneWidget);
    }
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

    await $(find.bySemanticsIdentifier('profile_cancel_button')).tap();
    await $.pumpAndSettle();
    expect(find.bySemanticsIdentifier('feed_tab'), findsOneWidget);
    expect($('Vote & Feedback'), findsOneWidget);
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

Future<void> _dismissIme(PatrolIntegrationTester $) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
  await $.pump();
}

Future<void> _deleteParityReflectionIfPresent(PatrolIntegrationTester $) async {
  if ($(_parityReflection).evaluate().isEmpty) return;
  if (_parityDeleteButton().evaluate().isEmpty) {
    return;
  }
  await $(_parityDeleteButton()).tap();
  await $.pumpAndSettle();
  await $(find.bySemanticsIdentifier('delete_own_reflection_confirm_button')).tap();
  await $.pumpAndSettle();
}
