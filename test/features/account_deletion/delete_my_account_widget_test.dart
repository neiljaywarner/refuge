import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:mocktail/mocktail.dart';
import 'package:patrol_finders/patrol_finders.dart';
import 'package:refuge4serverpod/src/features/account_deletion/data/account_deletion_provider.dart';
import 'package:refuge4serverpod/src/features/account_deletion/data/account_deletion_sinks.dart';
import 'package:refuge4serverpod/src/features/account_deletion/domain/account_deletion_exception.dart';
import 'package:refuge4serverpod/src/features/account_deletion/domain/account_deletion_record.dart';
import 'package:refuge4serverpod/src/features/auth/data/auth_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/data/feature_voting_repository.dart';
import 'package:refuge4serverpod/src/features/account_deletion/presentation/soft_delete_sign_in_notice.dart';
import 'package:refuge4serverpod/src/features/profile/data/profile_storage_service.dart';
import 'package:refuge4serverpod/src/features/profile/domain/member_profile.dart';
import 'package:refuge4serverpod/src/features/profile/presentation/member_profile_sheet.dart';

class MockAccountDeletionSink extends Mock implements AccountDeletionSink {}

void main() {
  setUpAll(() {
    registerFallbackValue(
      AccountDeletionRecord(
        userId: 'member-1',
        displayName: 'Fellow Member',
        email: 'tester@example.com',
        flavor: 'dev',
        deletedAt: DateTime.utc(2026, 10, 24),
      ),
    );
  });

  Future<ProviderContainer> pumpProfile(
    PatrolTester $, {
    bool signedIn = false,
    AccountDeletionRepository? repository,
  }) async {
    $.tester.view.physicalSize = const Size(1080, 2400);
    $.tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      $.tester.view.resetPhysicalSize();
      $.tester.view.resetDevicePixelRatio();
    });

    ProfileStorageService.instance.clear();

    final container = ProviderContainer(
      overrides: [
        authBackendTargetProvider.overrideWithValue(BackendTarget.inMemory),
        if (repository != null) accountDeletionRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(() async {
      await container.read(memberProfileProvider.notifier).signOut();
      container.dispose();
    });

    if (signedIn) {
      container
          .read(memberProfileProvider.notifier)
          .signIn(
            displayName: 'Fellow Member',
            email: 'tester@example.com',
            bio: 'Exploring Belong on the Spectrum',
            icocChurchAffiliation: 'I am not a member of an ICOC church',
          );
    }

    await $.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: MemberProfileDialog())),
      ),
    );
    await $.pump();
    return container;
  }

  group('Delete my account dialog', () {
    patrolWidgetTest('hides the action for a guest', ($) async {
      await pumpProfile($);

      expect($(const Key('delete_my_account_button')), findsNothing);
    });

    patrolWidgetTest('cancel returns without deleting the account', ($) async {
      final sink = InMemoryAccountDeletionSink();
      final repository = AccountDeletionRepository(sinks: [sink], flavor: 'dev');
      final container = await pumpProfile($, signedIn: true, repository: repository);

      await $(const Key('delete_my_account_button')).tap();
      await $.pumpAndSettle();
      expect(find.bySemanticsIdentifier('delete_my_account_dialog'), findsOneWidget);
      expect($(const Key('delete_my_account_confirm_field')), findsOneWidget);

      await $(const Key('delete_my_account_cancel_button')).tap();
      await $.pumpAndSettle();

      expect(find.bySemanticsIdentifier('delete_my_account_dialog'), findsNothing);
      expect(container.read(memberProfileProvider).isSignedIn, isTrue);
      expect(sink.records, isEmpty);
    });

    testWidgets('delete-account action identifiers own their tap actions', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final handle = tester.ensureSemantics();
      try {
        ProfileStorageService.instance.clear();
        final container = ProviderContainer(
          overrides: [authBackendTargetProvider.overrideWithValue(BackendTarget.inMemory)],
        );
        addTearDown(container.dispose);
        container
            .read(memberProfileProvider.notifier)
            .signIn(
              displayName: 'Fellow Member',
              email: 'tester@example.com',
              bio: 'Exploring Belong on the Spectrum',
              icocChurchAffiliation: 'I am not a member of an ICOC church',
            );
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: Scaffold(body: MemberProfileDialog())),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.bySemanticsIdentifier('delete_my_account_button'),
          240,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .getSemantics(find.bySemanticsIdentifier('delete_my_account_button'))
              .getSemanticsData()
              .hasAction(SemanticsAction.tap),
          isTrue,
        );

        await tester.tap(find.byKey(const Key('delete_my_account_button')));
        await tester.pumpAndSettle();
        expect(
          tester
              .getSemantics(find.bySemanticsIdentifier('delete_my_account_cancel_button'))
              .getSemanticsData()
              .hasAction(SemanticsAction.tap),
          isTrue,
        );
        expect(
          tester
              .getSemantics(find.bySemanticsIdentifier('delete_my_account_submit_button'))
              .getSemanticsData()
              .hasAction(SemanticsAction.tap),
          isTrue,
        );
      } finally {
        handle.dispose();
      }
    });

    testWidgets('confirm field keeps native text-field editing semantics', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final handle = tester.ensureSemantics();
      try {
        ProfileStorageService.instance.clear();
        final container = ProviderContainer(
          overrides: [authBackendTargetProvider.overrideWithValue(BackendTarget.inMemory)],
        );
        addTearDown(container.dispose);
        container
            .read(memberProfileProvider.notifier)
            .signIn(
              displayName: 'Fellow Member',
              email: 'tester@example.com',
              bio: 'Exploring Belong on the Spectrum',
              icocChurchAffiliation: 'I am not a member of an ICOC church',
            );
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: Scaffold(body: MemberProfileDialog())),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('delete_my_account_button')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const Key('delete_my_account_confirm_field')), 'DEL');
        await tester.pumpAndSettle();

        SemanticsData? editable;
        void visit(SemanticsNode node) {
          final data = node.getSemanticsData();
          if (data.flagsCollection.isTextField) editable = data;
          node.visitChildren((child) {
            visit(child);
            return true;
          });
        }

        visit(tester.getSemantics(find.byKey(const Key('delete_my_account_confirm_field'))));
        expect(editable, isNotNull);
        expect(editable!.value, 'DEL');
        expect(editable!.hasAction(SemanticsAction.setText), isTrue);
        expect(editable!.hasAction(SemanticsAction.setSelection), isTrue);
      } finally {
        handle.dispose();
      }
    });

    patrolWidgetTest('requires DELETE and then signs the member out', ($) async {
      final sink = InMemoryAccountDeletionSink();
      final repository = AccountDeletionRepository(sinks: [sink], flavor: 'dev');
      final container = await pumpProfile($, signedIn: true, repository: repository);

      expect($(const Key('delete_my_account_button')), findsOneWidget);
      await $(const Key('delete_my_account_button')).tap();
      await $.pumpAndSettle();

      await $(const Key('delete_my_account_confirm_field')).enterText('nope');
      await $(const Key('delete_my_account_submit_button')).tap();
      await $.pump();

      expect($(const Key('delete_my_account_error_text')), findsOneWidget);
      expect($(AccountDeletionMessages.confirmationRequired), findsOneWidget);
      expect(container.read(memberProfileProvider).isSignedIn, isTrue);
      expect(sink.records, isEmpty);

      await $(const Key('delete_my_account_confirm_field')).enterText('DELETE');
      await $(const Key('delete_my_account_submit_button')).tap();
      await $.pumpAndSettle();

      expect(container.read(memberProfileProvider).isSignedIn, isFalse);
      expect(sink.records.values.single.deletionKind, 'soft');
      expect(sink.records.values.single.email, 'tester@example.com');
    });

    patrolWidgetTest('keeps the member signed in when a backend fails', ($) async {
      final sink = MockAccountDeletionSink();
      when(() => sink.name).thenReturn('firestore');
      when(() => sink.softDelete(any())).thenThrow(Exception('permission-denied'));
      when(
        () => sink.isSoftDeleted(
          userId: any(named: 'userId'),
          flavor: any(named: 'flavor'),
        ),
      ).thenAnswer((_) async => false);

      final container = await pumpProfile(
        $,
        signedIn: true,
        repository: AccountDeletionRepository(sinks: [sink], flavor: 'prod'),
      );

      await $(const Key('delete_my_account_button')).tap();
      await $.pumpAndSettle();
      await $(const Key('delete_my_account_confirm_field')).enterText('DELETE');
      await $(const Key('delete_my_account_submit_button')).tap();
      await $.pumpAndSettle();

      expect($(AccountDeletionMessages.backendFailed), findsOneWidget);
      expect(container.read(memberProfileProvider).isSignedIn, isTrue);
      verify(() => sink.softDelete(any())).called(1);
    });
  });

  patrolWidgetTest('shows the blocked sign-in notice', ($) async {
    await $.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SoftDeleteSignInNotice(
            message: 'This account was deleted. Sign-in is turned off. Your posts are still here.',
          ),
        ),
      ),
    );
    expect($(const Key('soft_delete_sign_in_blocked')), findsOneWidget);
    expect(
      $('This account was deleted. Sign-in is turned off. Your posts are still here.'),
      findsOneWidget,
    );
  });
}
