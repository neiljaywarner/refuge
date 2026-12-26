import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol_finders/patrol_finders.dart';
import 'package:refuge4serverpod/main.dart';

void main() {
  group('Refuge App & PostRepository Widget Tests', () {
    late LocalPostRepository repository;

    setUp(() {
      repository = LocalPostRepository();
    });

    Future<void> pumpApp(PatrolTester $) async {
      $.tester.view.physicalSize = const Size(430, 1600);
      $.tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        $.tester.view.resetPhysicalSize();
        $.tester.view.resetDevicePixelRatio();
      });
      await $.pumpWidgetAndSettle(RefugeApp(repository: repository));
    }

    patrolWidgetTest('Renders Refuge header, seeded posts, and space navigation', ($) async {
      await pumpApp($);

      // Verify title & calm-tech subtitle
      expect($('Refuge'), findsOneWidget);
      expect($(RegExp('Calm Tech')), findsOneWidget);

      // Default feed is Prayer Sanctuary. The switcher uses space names, not hashes.
      expect($(Key('space_switcher_popup_button')), findsOneWidget);
      expect($('Prayer Sanctuary'), findsWidgets);
      await $(Key('space_switcher_popup_button')).tap();
      expect($('📖 Weekly Study'), findsOneWidget);
      expect($('#weekly-study'), findsNothing);
      expect($('#prayer-sanctuary'), findsNothing);

      // Verify seeded posts in default 'prayer' space
      expect($('David M. (UK)'), findsOneWidget);
      expect($('Elena R. (Colorado)'), findsOneWidget);
      // Pastor Thomas is in 'study' space, so shouldn't appear in 'prayer'
      expect($('Pastor Thomas (Melbourne)'), findsNothing);
    });

    patrolWidgetTest('Switching space updates the stream of posts', ($) async {
      await pumpApp($);

      await $(Key('space_switcher_popup_button')).tap();
      await $('📖 Weekly Study').tap();

      // Now Pastor Thomas should be visible, and David M. should not
      expect($('Pastor Thomas (Melbourne)'), findsOneWidget);
      expect($('David M. (UK)'), findsNothing);

      await $(Key('space_switcher_popup_button')).tap();
      await $('📢 Announcements').tap();

      expect($('Belong Leadership'), findsOneWidget);
      expect($('David M. (UK)'), findsNothing);
      expect($('Pastor Thomas (Melbourne)'), findsNothing);
    });

    patrolWidgetTest('Toggling sensory themes switches theme mode without errors', ($) async {
      await pumpApp($);

      // Tap 'Dark' (charcoal) via Sensory Themes menu
      await $(find.byTooltip('Sensory Themes')).tap();
      await $('Dark').tap();

      // Tap 'Contrast' via Sensory Themes menu
      await $(find.byTooltip('Sensory Themes')).tap();
      await $('Contrast').tap();

      // Tap 'Clean' via Sensory Themes menu
      await $(find.byTooltip('Sensory Themes')).tap();
      await $('Clean').tap();

      // Tap 'Sage' via Sensory Themes menu
      await $(find.byTooltip('Sensory Themes')).tap();
      await $('Sage').tap();

      expect($('Refuge'), findsOneWidget);
    });

    patrolWidgetTest('Publishing a reflection adds it to the top of the feed', ($) async {
      await pumpApp($);

      const testContent = 'Grateful for quiet moments of stillness in a hurried world.';

      // Compact composer expands on tap, then accepts the reflection.
      await $(const Key('reflection_composer_input')).tap();
      await $.pumpAndSettle();
      await $(const Key('reflection_composer_input')).enterText(testContent);

      // Tap 'Publish Reflection'
      await $('Publish Reflection').tap();
      await $.pumpAndSettle();

      // Verify the new post is rendered
      expect($(testContent), findsOneWidget);
      expect($('Fellowship Member'), findsOneWidget);

      // Verify input field was cleared
      final textField = $.tester.widget<TextField>(find.byType(TextField));
      expect(textField.controller?.text, isEmpty);
    });

    patrolWidgetTest('Incrementing qualitative care reactions updates counts', ($) async {
      await pumpApp($);

      // Find first '🙏 6 Praying' button
      final prayingButton = $('6 Praying');
      expect(prayingButton, findsOneWidget);

      // Tap pray reaction
      await prayingButton.tap();
      await $.pumpAndSettle();

      // Verify it incremented to 7
      expect($('7 Praying'), findsOneWidget);
      expect($('6 Praying'), findsNothing);

      // Find '🤍 4 Support' button
      final supportButton = $('4 Support');
      expect(supportButton, findsOneWidget);

      // Tap support reaction
      await supportButton.tap();
      await $.pumpAndSettle();

      // Verify incremented to 5
      expect($('5 Support'), findsOneWidget);
      expect($('4 Support'), findsNothing);
    });

    patrolWidgetTest('Filtering by tone tags displays only matching posts', ($) async {
      await pumpApp($);

      // Initially in 'prayer' space: David M. has [Prayer Request], Elena R. has [Comfort Only]
      expect($('David M. (UK)'), findsOneWidget);
      expect($('Elena R. (Colorado)'), findsOneWidget);

      // Tone filters live in the compact popup after #671.
      await $(const Key('tone_filter_popup_button')).tap();
      await $.pumpAndSettle();
      await $(const Key('tone_filter_chip_comfort_only')).tap();
      await $.pumpAndSettle();

      // Elena should be present, David should be filtered out
      expect($('Elena R. (Colorado)'), findsOneWidget);
      expect($('David M. (UK)'), findsNothing);

      // Switch filter back to 'All'
      await $(const Key('tone_filter_popup_button')).tap();
      await $.pumpAndSettle();
      await $(const Key('tone_filter_chip_all')).tap();
      await $.pumpAndSettle();

      expect($('David M. (UK)'), findsOneWidget);
      expect($('Elena R. (Colorado)'), findsOneWidget);
    });

    patrolWidgetTest('Calm-tech meme gallery allows selecting and dismissing meme', ($) async {
      $.tester.view.devicePixelRatio = 1.0;
      $.tester.view.physicalSize = const Size(430, 1600);
      addTearDown(() {
        $.tester.view.resetPhysicalSize();
        $.tester.view.resetDevicePixelRatio();
      });

      await pumpApp($);

      // Compact composer exposes Add Meme / GIF on a phone-width layout.
      final addMemeButton = $(const Key('composer_add_meme_compact_button'));
      expect(addMemeButton, findsOneWidget);

      // Open gallery modal
      await addMemeButton.tap();

      expect($('Attach media'), findsOneWidget);
      await $(const Key('attach_media_more')).tap();
      await $(const Key('attach_media_memes')).tap();
      expect($('Elijah Under the Broom Tree'), findsOneWidget);

      await $('Elijah Under the Broom Tree').tap();

      // Modal is dismissed, attachment preview banner is shown
      expect($('Attached: Elijah Under the Broom Tree'), findsOneWidget);
      expect($('Change Meme'), findsOneWidget);

      // Dismiss the meme
      await $(Icons.close).first.tap();

      // Preview banner is gone, button returns to 'Add Meme / GIF'
      expect($('Attached: Elijah Under the Broom Tree'), findsNothing);
      expect($('Add Meme / GIF'), findsOneWidget);
    });
  });
}
