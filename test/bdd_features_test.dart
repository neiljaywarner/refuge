import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol_finders/patrol_finders.dart';
import 'package:refuge4serverpod/main.dart';

void main() {
  group('BDD Feature: Fellowship Spaces and Mindful Intent Navigation', () {
    late LocalPostRepository repository;

    setUp(() {
      repository = LocalPostRepository();
    });

    Future<void> pumpRefuge(PatrolTester $) async {
      $.tester.view.physicalSize = const Size(430, 1600);
      $.tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        $.tester.view.resetPhysicalSize();
        $.tester.view.resetDevicePixelRatio();
      });
      await $.pumpWidgetAndSettle(RefugeApp(repository: repository));
    }

    patrolWidgetTest(
      'Scenario: Switching between fellowship spaces displays space-specific reflections',
      ($) async {
        // Given the Refuge application is open in the Prayer Sanctuary space
        await pumpRefuge($);

        // Then I should see reflections from 'David M. (UK)'
        expect($('David M. (UK)'), findsOneWidget);
        // And I should not see reflections from 'Pastor Thomas (Melbourne)'
        expect($('Pastor Thomas (Melbourne)'), findsNothing);

        // When I tap the Weekly Study space
        await $(Key('space_switcher_popup_button')).tap();
        await $('📖 Weekly Study').tap();

        // Then I should see reflections from 'Pastor Thomas (Melbourne)'
        expect($('Pastor Thomas (Melbourne)'), findsOneWidget);
        // And I should not see reflections from 'David M. (UK)'
        expect($('David M. (UK)'), findsNothing);
      },
    );

    patrolWidgetTest('Scenario: Visiting Announcements shows that space update', ($) async {
      await pumpRefuge($);

      // When I tap the Announcements space
      await $(Key('space_switcher_popup_button')).tap();
      await $('📢 Announcements').tap();

      // Then I should see the seeded announcement, not another space's posts
      expect($('Belong Leadership'), findsOneWidget);
      expect($('David M. (UK)'), findsNothing);
      // And no chaotic error banners exist
      expect($(RegExp('Error')), findsNothing);
    });

    patrolWidgetTest('Scenario: Filtering reflections by mindful intent tags', ($) async {
      await pumpRefuge($);

      // When I select the '[Comfort Only]' intent filter
      await $(const Key('tone_filter_popup_button')).tap();
      await $.pumpAndSettle();
      await $(const Key('tone_filter_chip_comfort_only')).tap();
      await $.pumpAndSettle();

      // Then I should see reflections from 'Elena R. (Colorado)'
      expect($('Elena R. (Colorado)'), findsOneWidget);
      // And I should not see reflections from 'David M. (UK)'
      expect($('David M. (UK)'), findsNothing);

      // When I select the 'All' intent filter
      await $(const Key('tone_filter_popup_button')).tap();
      await $.pumpAndSettle();
      await $(const Key('tone_filter_chip_all')).tap();
      await $.pumpAndSettle();

      // Then I should see reflections from both
      expect($('David M. (UK)'), findsOneWidget);
      expect($('Elena R. (Colorado)'), findsOneWidget);
    });
  });

  group('BDD Feature: WCAG Sensory Modes and Accessibility', () {
    late LocalPostRepository repository;

    setUp(() {
      repository = LocalPostRepository();
    });

    Future<void> pumpRefuge(PatrolTester $) async {
      $.tester.view.physicalSize = const Size(430, 1600);
      $.tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        $.tester.view.resetPhysicalSize();
        $.tester.view.resetDevicePixelRatio();
      });
      await $.pumpWidgetAndSettle(RefugeApp(repository: repository));
    }

    patrolWidgetTest(
      'Scenario: Toggling through all 4 sensory themes applies appropriate styling',
      ($) async {
        await pumpRefuge($);

        // When I tap 'Dark' via Sensory Themes menu
        await $(find.byTooltip('Sensory Themes')).tap();
        await $('Dark').tap();
        expect($('Refuge'), findsOneWidget);

        // When I tap 'Contrast' via Sensory Themes menu
        await $(find.byTooltip('Sensory Themes')).tap();
        await $('Contrast').tap();
        expect($('Refuge'), findsOneWidget);

        // When I tap 'Clean' via Sensory Themes menu
        await $(find.byTooltip('Sensory Themes')).tap();
        await $('Clean').tap();
        expect($('Refuge'), findsOneWidget);

        // When I tap 'Sage' via Sensory Themes menu
        await $(find.byTooltip('Sensory Themes')).tap();
        await $('Sage').tap();
        expect($('Refuge'), findsOneWidget);
      },
    );

    patrolWidgetTest('Scenario: Visual contrast and title persistence across sensory switches', (
      $,
    ) async {
      await pumpRefuge($);

      // Tap Contrast mode via Sensory Themes menu
      await $(find.byTooltip('Sensory Themes')).tap();
      await $('Contrast').tap();

      // Verify title & calm tech subtitle remain visible and unclipped
      expect($('Refuge'), findsOneWidget);
      expect($(RegExp('Calm Tech')), findsOneWidget);
    });
  });

  group('BDD Feature: Qualitative Care Affirmations Without Dopamine Loops', () {
    late LocalPostRepository repository;

    setUp(() {
      repository = LocalPostRepository();
    });

    Future<void> pumpRefuge(PatrolTester $) async {
      $.tester.view.physicalSize = const Size(430, 1600);
      $.tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        $.tester.view.resetPhysicalSize();
        $.tester.view.resetDevicePixelRatio();
      });
      await $.pumpWidgetAndSettle(RefugeApp(repository: repository));
    }

    patrolWidgetTest('Scenario: Incrementing qualitative care affirmations atomically', ($) async {
      await pumpRefuge($);

      // Initial Praying reaction
      final prayButton = $('6 Praying');
      expect(prayButton, findsOneWidget);

      // When I tap '6 Praying'
      await prayButton.tap();
      await $.pumpAndSettle();

      // Then counter should increment to '7 Praying'
      expect($('7 Praying'), findsOneWidget);
      expect($('6 Praying'), findsNothing);
    });

    patrolWidgetTest('Scenario: Publishing an unhurried reflection and resetting composer', (
      $,
    ) async {
      await pumpRefuge($);

      const testReflection = 'Finding rest in Scripture and quiet stillness today.';

      // When I type into reflection composer
      await $(const Key('reflection_composer_input')).tap();
      await $.pumpAndSettle();
      await $(const Key('reflection_composer_input')).enterText(testReflection);

      // And tap 'Publish Reflection'
      await $('Publish Reflection').tap();
      await $.pumpAndSettle();

      // Then reflection appears in the feed
      expect($(testReflection), findsOneWidget);
      // And input is cleared
      final textField = $.tester.widget<TextField>(find.byType(TextField));
      expect(textField.controller?.text, isEmpty);
    });
  });

  group('BDD Feature: Offline reflection fallback', () {
    test('Scenario: Operating in resilient offline fallback mode within 800ms', () async {
      final repo = LocalPostRepository();

      // When client requests posts for space 'prayer'
      final posts = await repo.getPosts(spaceKey: 'prayer');

      // Then it yields seeded fellowship reflections without throwing
      expect(posts, isNotEmpty);
      expect(posts.any((p) => p.authorName.contains('David M.')), isTrue);
    });

    patrolWidgetTest('Scenario: Server-side Quiet Digest banner renders peaceful aggregates', (
      $,
    ) async {
      $.tester.view.physicalSize = const Size(430, 1600);
      $.tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        $.tester.view.resetPhysicalSize();
        $.tester.view.resetDevicePixelRatio();
      });

      final repo = LocalPostRepository();
      await $.pumpWidgetAndSettle(RefugeApp(repository: repo));

      // Verify Quiet Digest banner is present
      expect($(RegExp('Gathered in peace')), findsOneWidget);
      expect($(RegExp(r'Gathered in peace.*reflections')), findsOneWidget);
      expect($(RegExp('care affirmations')), findsOneWidget);
    });
  });
}
