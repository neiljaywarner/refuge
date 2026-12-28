import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:patrol_finders/patrol_finders.dart';
import 'package:refuge4serverpod/src/features/auth/data/auth_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/data/feature_voting_repository.dart';
import 'package:refuge4serverpod/src/features/profile/data/profile_storage_service.dart';
import 'package:refuge4serverpod/src/features/profile/domain/member_profile.dart';
import 'package:refuge4serverpod/src/features/profile/presentation/member_profile_sheet.dart';

void main() {
  group('MemberProfileDialog BDD Widget Tests (#93)', () {
    setUp(() {
      ProfileStorageService.instance.clear();
    });

    tearDown(() {
      ProfileStorageService.instance.clear();
    });
    patrolWidgetTest('displays validation error if saved without selecting church affiliation', (
      $,
    ) async {
      $.tester.view.physicalSize = const Size(1080, 2400);
      $.tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        $.tester.view.resetPhysicalSize();
        $.tester.view.resetDevicePixelRatio();
      });

      final container = ProviderContainer(
        overrides: [authBackendTargetProvider.overrideWithValue(BackendTarget.inMemory)],
      );
      addTearDown(container.dispose);

      await $.pumpWidgetAndSettle(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: MemberProfileDialog())),
        ),
      );

      // Verify header and required indicator
      expect($('Member Profile & Sign-In'), findsOneWidget);
      expect($('Which ICOC church do you attend?'), findsOneWidget);

      // Enter name & email
      await $(const Key('profile_display_name_field')).enterText('Test Member');
      await $(const Key('profile_email_field')).enterText('test@belong.org');

      // Attempt to save without choosing church affiliation
      await $(const Key('profile_save_sign_in_button')).tap();
      await $.pump();

      // Verify validation error banner is displayed
      expect($(const Key('profile_affiliation_error_text')), findsOneWidget);
      expect(
        $(
          'Please select which ICOC church you attend, or choose "I am not a member of an ICOC church".',
        ),
        findsOneWidget,
      );

      // User should still not be signed in
      expect(container.read(memberProfileProvider).isSignedIn, isFalse);
    });

    patrolWidgetTest('signs in successfully when an ICOC church is selected', ($) async {
      $.tester.view.physicalSize = const Size(1080, 2400);
      $.tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        $.tester.view.resetPhysicalSize();
        $.tester.view.resetDevicePixelRatio();
      });

      final container = ProviderContainer(
        overrides: [authBackendTargetProvider.overrideWithValue(BackendTarget.inMemory)],
      );
      addTearDown(container.dispose);

      await $.pumpWidgetAndSettle(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: MemberProfileDialog())),
        ),
      );

      await $(const Key('profile_display_name_field')).enterText('Marty');
      await $(const Key('profile_email_field')).enterText('marty@belongonthespectrum.com');

      // Open dropdown and select 'DFW Church (Partner)'
      await $(const Key('profile_church_affiliation_dropdown')).tap();
      await $.pumpAndSettle();

      await $('DFW Church (Partner)').last.tap();
      await $.pumpAndSettle();

      // Tap save
      await $(const Key('profile_save_sign_in_button')).tap();
      await $.pumpAndSettle();

      final profile = container.read(memberProfileProvider);
      expect(profile.isSignedIn, isTrue);
      expect(profile.displayName, 'Marty');
      expect(profile.icocChurchAffiliation, 'DFW Church (Partner)');
      expect(profile.isIcocMember, isTrue);
    });

    patrolWidgetTest('signs in successfully when selecting "I am not a member of an ICOC church"', (
      $,
    ) async {
      $.tester.view.physicalSize = const Size(1080, 2400);
      $.tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        $.tester.view.resetPhysicalSize();
        $.tester.view.resetDevicePixelRatio();
      });

      final container = ProviderContainer(
        overrides: [authBackendTargetProvider.overrideWithValue(BackendTarget.inMemory)],
      );
      addTearDown(container.dispose);

      await $.pumpWidgetAndSettle(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: MemberProfileDialog())),
        ),
      );

      await $(const Key('profile_display_name_field')).enterText('Jordan NonMember');
      await $(const Key('profile_email_field')).enterText('jordan@example.com');

      // Open dropdown and select non-member option
      await $(const Key('profile_church_affiliation_dropdown')).tap();
      await $.pumpAndSettle();

      await $('I am not a member of an ICOC church').last.tap();
      await $.pumpAndSettle();

      // Tap save
      await $(const Key('profile_save_sign_in_button')).tap();
      await $.pumpAndSettle();

      final profile = container.read(memberProfileProvider);
      expect(profile.isSignedIn, isTrue);
      expect(profile.displayName, 'Jordan NonMember');
      expect(profile.icocChurchAffiliation, 'I am not a member of an ICOC church');
      expect(profile.isIcocMember, isFalse);
    });

    patrolWidgetTest(
      'signs in successfully when typing a custom free-form church affiliation into the blank required field',
      ($) async {
        $.tester.view.physicalSize = const Size(1080, 2400);
        $.tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          $.tester.view.resetPhysicalSize();
          $.tester.view.resetDevicePixelRatio();
        });

        final container = ProviderContainer(
          overrides: [authBackendTargetProvider.overrideWithValue(BackendTarget.inMemory)],
        );
        addTearDown(container.dispose);

        await $.pumpWidgetAndSettle(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: Scaffold(body: MemberProfileDialog())),
          ),
        );

        await $(const Key('profile_display_name_field')).enterText('London Disciple');
        await $(const Key('profile_email_field')).enterText('london@belongonthespectrum.com');

        // Enter a free-form custom ICOC congregation
        await $(const Key('profile_church_affiliation_dropdown'))
            .enterText('London International Church of Christ');
        await $.pumpAndSettle();

        // Tap save
        await $(const Key('profile_save_sign_in_button')).tap();
        await $.pumpAndSettle();

        final profile = container.read(memberProfileProvider);
        expect(profile.isSignedIn, isTrue);
        expect(profile.displayName, 'London Disciple');
        expect(profile.icocChurchAffiliation, 'London International Church of Christ');
        expect(profile.isIcocMember, isTrue);
      },
    );

    patrolWidgetTest('renders accessible close button in header (#167)', ($) async {
      await $.pumpWidgetAndSettle(
        const ProviderScope(
          child: MaterialApp(home: Scaffold(body: MemberProfileDialog())),
        ),
      );

      expect($(const Key('profile_sheet_close_button')), findsOneWidget);
    });

    patrolWidgetTest(
      'combines First Name and Last Name cleanly and removes secondary auth launcher clutter (#672)',
      ($) async {
        $.tester.view.physicalSize = const Size(1080, 2400);
        $.tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          $.tester.view.resetPhysicalSize();
          $.tester.view.resetDevicePixelRatio();
        });

        final container = ProviderContainer(
          overrides: [authBackendTargetProvider.overrideWithValue(BackendTarget.inMemory)],
        );
        addTearDown(container.dispose);

        // Sign in initially with default 'Fellowship Member'
        container
            .read(memberProfileProvider.notifier)
            .signIn(
              displayName: 'Fellowship Member',
              email: 'member@belongonthespectrum.org',
              icocChurchAffiliation: 'DFW Church (Partner)',
            );

        await $.pumpWidgetAndSettle(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: Scaffold(body: MemberProfileDialog())),
          ),
        );

        // Verify messy secondary launchers and jargon are gone
        expect($(const Key('profile_open_firebase_auth_button')), findsNothing);
        expect($('Open Firebase Account Profile & Security'), findsNothing);
        expect($('1-Tap Sign-In (Appwrite OAuth2 Ready · ADR-0009)'), findsNothing);
        expect($(find.textContaining('firebase_auth')), findsNothing);

        // Verify clean email subtitle and 'Save Profile' button label when signed in
        expect($('member@belongonthespectrum.org'), findsOneWidget);
        expect($('Save Profile'), findsOneWidget);

        // Enter First Name and Last Name
        await $(const Key('profile_display_name_field')).enterText('Grace');
        await $(const Key('profile_last_name_field')).enterText('Hopper');
        await $(const Key('profile_save_sign_in_button')).tap();
        await $.pumpAndSettle();

        final updated = container.read(memberProfileProvider);
        expect(updated.displayName, 'Grace Hopper');
        expect(updated.firstName, 'Grace');
        expect(updated.lastName, 'Hopper');
      },
    );

    testWidgets('profile action identifiers own their tap actions', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final handle = tester.ensureSemantics();
      try {
        final container = ProviderContainer(
          overrides: [authBackendTargetProvider.overrideWithValue(BackendTarget.inMemory)],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: Scaffold(body: MemberProfileDialog())),
          ),
        );
        await tester.pumpAndSettle();

        for (final identifier in [
          'edit_avatar_button',
          'profile_save_button',
          'profile_cancel_button',
        ]) {
          final node = tester.getSemantics(find.bySemanticsIdentifier(identifier));
          expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
        }
      } finally {
        handle.dispose();
      }
    });

    testWidgets('profile fields keep native text-field editing semantics', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final handle = tester.ensureSemantics();
      try {
        final container = ProviderContainer(
          overrides: [authBackendTargetProvider.overrideWithValue(BackendTarget.inMemory)],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: Scaffold(body: MemberProfileDialog())),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('profile_display_name_field')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('profile_display_name_field')),
          'Fellow Member',
        );
        await tester.pumpAndSettle();
        _expectNativeEditableField(
          tester,
          key: const Key('profile_display_name_field'),
          value: 'Fellow Member',
        );

        await tester.tap(find.byKey(const Key('profile_bio_field')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const Key('profile_bio_field')), 'A quiet note.');
        await tester.pumpAndSettle();
        _expectNativeEditableField(
          tester,
          key: const Key('profile_bio_field'),
          value: 'A quiet note.',
        );
      } finally {
        handle.dispose();
      }
    });
  });
}

void _expectNativeEditableField(WidgetTester tester, {required Key key, required String value}) {
  SemanticsData? editable;
  void visit(SemanticsNode node) {
    final data = node.getSemanticsData();
    if (data.flagsCollection.isTextField) editable = data;
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(tester.getSemantics(find.byKey(key)));
  expect(editable, isNotNull);
  expect(editable!.value, value);
  expect(editable!.hasAction(SemanticsAction.setText), isTrue);
  expect(editable!.hasAction(SemanticsAction.setSelection), isTrue);
}
