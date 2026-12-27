import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge4serverpod/src/core/config/feature_votes_backend_mode.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:refuge4serverpod/src/features/feedback/data/feature_votes_providers.dart';
import 'package:refuge4serverpod/src/features/feedback/data/feature_voting_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/data/firestore_feature_votes_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/data/powersync_feature_votes_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/data/vote_storage_service.dart';
import 'package:refuge4serverpod/src/features/feedback/domain/feature_votes_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/domain/feedback_and_voting_models.dart';
import 'package:refuge4serverpod/src/features/feedback/presentation/belong_feedback_and_voting_sheet.dart';

void main() {
  group('Feature Votes provider isolation', () {
    test('in-memory catalog override keeps tallies off Firestore', () {
      final container = ProviderContainer(
        overrides: [
          featureVotingRepositoryProvider.overrideWithValue(InMemoryFeatureVotingRepository()),
        ],
      );
      addTearDown(container.dispose);
      expect(
        container.read(featureVotesRepositoryProvider),
        isA<CatalogIsolatedFeatureVotesRepository>(),
      );
    });

    test('in-memory catalog override keeps a local vote after hydration', () async {
      final container = ProviderContainer(
        overrides: [
          featureVotingRepositoryProvider.overrideWithValue(InMemoryFeatureVotingRepository()),
        ],
      );
      addTearDown(container.dispose);
      final featureId = container.read(featureVotingProvider).last.id;
      container.read(featureVotingProvider.notifier).toggleVote(featureId);
      expect(
        container.read(featureVotingProvider).firstWhere((item) => item.id == featureId).votes,
        1,
      );
      await pumpEventQueue();
      expect(
        container.read(featureVotingProvider).firstWhere((item) => item.id == featureId).votes,
        1,
      );
    });

    test('in-memory backend target keeps tallies off Firestore', () {
      final container = ProviderContainer(
        overrides: [featureVotingBackendTargetProvider.overrideWithValue(BackendTarget.inMemory)],
      );
      addTearDown(container.dispose);
      expect(
        container.read(featureVotesRepositoryProvider),
        isA<CatalogIsolatedFeatureVotesRepository>(),
      );
    });

    test('production catalog still defaults Feature Votes to Firestore', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(featureVotingRepositoryProvider).target, isNot(BackendTarget.inMemory));
      expect(container.read(backendModeProvider), BackendMode.firestore);
    });
  });

  group('Feature Votes optimistic queue hardening', () {
    setUp(VoteStorageService.instance.clear);
    tearDown(VoteStorageService.instance.clear);

    Future<void> pumpSheet(
      WidgetTester tester, {
      required FeatureVotesRepository votesRepo,
      FeatureVotingRepository? votingRepo,
      String? Function()? memberId,
      BackendMode? backendMode,
    }) async {
      tester.view.physicalSize = const Size(1000, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            featureVotingRepositoryProvider.overrideWithValue(
              votingRepo ?? InMemoryFeatureVotingRepository(),
            ),
            featureVotesRepositoryProvider.overrideWithValue(votesRepo),
            featureVotesMemberIdProvider.overrideWithValue(memberId ?? () => 'tester'),
            if (backendMode != null) backendModeProvider.overrideWithValue(backendMode),
          ],
          child: const MaterialApp(home: Scaffold(body: BelongFeedbackAndVotingSheet())),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> revealVoteButton(WidgetTester tester, String featureId) async {
      await tester.dragUntilVisible(
        find.byKey(Key('vote_button_$featureId')),
        find.byType(ListView).first,
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
    }

    Finder voteCount(String featureId, String count) =>
        find.descendant(of: find.byKey(Key('vote_button_$featureId')), matching: find.text(count));

    testWidgets('guest PowerSync hydration keeps the local vote increment', (tester) async {
      await pumpSheet(
        tester,
        votesRepo: PowerSyncFeatureVotesRepository(),
        memberId: () => null,
        backendMode: BackendMode.powersync,
      );
      await revealVoteButton(tester, 'planned-google-sign-in');
      expect(voteCount('planned-google-sign-in', '0'), findsOneWidget);
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pumpAndSettle();
      expect(voteCount('planned-google-sign-in', '1'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('vote_button_planned-google-sign-in')),
          matching: find.byIcon(Icons.thumb_up),
        ),
        findsOneWidget,
      );
    });

    testWidgets('guest PowerSync hydration still clears stale catalog tallies', (tester) async {
      await pumpSheet(
        tester,
        votesRepo: PowerSyncFeatureVotesRepository(),
        votingRepo: _TalliedCatalogVotingRepository(),
        memberId: () => null,
        backendMode: BackendMode.powersync,
      );
      await revealVoteButton(tester, 'planned-native-store-apps');
      expect(voteCount('planned-native-store-apps', '0'), findsOneWidget);
    });

    testWidgets('failed on/off writes roll back to the last confirmed server state', (
      tester,
    ) async {
      final votesRepo = _HoldThenFailFeatureVotesRepository(
        InMemoryFeatureVotesRepository(
          seed: [
            const FeatureVoteRecord(
              featureId: 'planned-google-sign-in',
              votes: 1,
              voterIds: ['member-a'],
            ),
          ],
        ),
      );
      await pumpSheet(tester, votesRepo: votesRepo);
      await revealVoteButton(tester, 'planned-google-sign-in');
      expect(voteCount('planned-google-sign-in', '1'), findsOneWidget);
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pump();
      expect(votesRepo.holds, hasLength(1));
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pump();
      expect(votesRepo.queuedWantVoted, [true]);
      votesRepo.holds.first.complete();
      await tester.pump();
      await tester.pump();
      expect(votesRepo.holds, hasLength(2));
      votesRepo.holds.last.complete();
      await tester.pumpAndSettle();
      expect(voteCount('planned-google-sign-in', '1'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('vote_button_planned-google-sign-in')),
          matching: find.byIcon(Icons.thumb_up_alt_outlined),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('vote_save_error_banner')), findsOneWidget);
    });

    testWidgets('failed write rolls back to the confirmed server tally, not the optimistic count', (
      tester,
    ) async {
      final votesRepo = _SucceedThenFailFeatureVotesRepository(
        InMemoryFeatureVotesRepository(
          seed: [
            const FeatureVoteRecord(
              featureId: 'planned-google-sign-in',
              votes: 1,
              voterIds: ['member-a'],
            ),
          ],
        ),
      );
      await pumpSheet(tester, votesRepo: votesRepo);
      await revealVoteButton(tester, 'planned-google-sign-in');
      votesRepo.holdList = Completer<void>();
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pump();
      await tester.pump();
      expect(voteCount('planned-google-sign-in', '2'), findsOneWidget);
      votesRepo.failNext = true;
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pumpAndSettle();
      expect(voteCount('planned-google-sign-in', '6'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('vote_button_planned-google-sign-in')),
          matching: find.byIcon(Icons.thumb_up),
        ),
        findsOneWidget,
      );
      votesRepo.holdList!.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('failed write restores the pre-tap vote when hydration never confirmed', (
      tester,
    ) async {
      await pumpSheet(tester, votesRepo: _HydrateAndWriteFailFeatureVotesRepository());
      await revealVoteButton(tester, 'planned-google-sign-in');
      expect(voteCount('planned-google-sign-in', '0'), findsOneWidget);
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pumpAndSettle();
      expect(voteCount('planned-google-sign-in', '0'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('vote_button_planned-google-sign-in')),
          matching: find.byIcon(Icons.thumb_up_alt_outlined),
        ),
        findsOneWidget,
      );
      expect(VoteStorageService.instance.isFeatureVoted('planned-google-sign-in'), isFalse);
      expect(find.byKey(const Key('vote_save_error_banner')), findsOneWidget);
    });

    testWidgets('same-value overlapping taps keep pending protection by revision', (tester) async {
      final votesRepo = _HoldableFeatureVotesRepository(
        InMemoryFeatureVotesRepository(
          seed: [
            const FeatureVoteRecord(
              featureId: 'planned-google-sign-in',
              votes: 1,
              voterIds: ['member-a'],
            ),
          ],
        ),
      )..holdVotes = true;
      await pumpSheet(tester, votesRepo: votesRepo);
      await revealVoteButton(tester, 'planned-google-sign-in');
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pump();
      expect(votesRepo.holds, hasLength(1));
      votesRepo.holds.first.complete();
      await tester.pump();
      await tester.pump();
      expect(voteCount('planned-google-sign-in', '2'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('vote_button_planned-google-sign-in')),
          matching: find.byIcon(Icons.thumb_up),
        ),
        findsOneWidget,
      );
      for (final hold in votesRepo.holds.skip(1)) {
        if (!hold.isCompleted) hold.complete();
      }
      votesRepo.holdVotes = false;
      await tester.pumpAndSettle();
      expect(voteCount('planned-google-sign-in', '2'), findsOneWidget);
    });

    testWidgets('queued writes keep the Firebase UID captured at tap time', (tester) async {
      var uid = 'member-a';
      final votesRepo = _HoldableFeatureVotesRepository(
        InMemoryFeatureVotesRepository(
          seed: [
            const FeatureVoteRecord(
              featureId: 'planned-google-sign-in',
              votes: 1,
              voterIds: ['seed-member'],
            ),
          ],
        ),
      )..holdVotes = true;
      await pumpSheet(tester, votesRepo: votesRepo, memberId: () => uid);
      await revealVoteButton(tester, 'planned-google-sign-in');
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pump();
      expect(votesRepo.holds, hasLength(1));
      uid = 'member-b';
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pump();
      votesRepo.holds.first.complete();
      await tester.pump();
      await tester.pump();
      expect(votesRepo.holds, hasLength(2));
      votesRepo.holds.last.complete();
      votesRepo.holdVotes = false;
      await tester.pumpAndSettle();
      expect(votesRepo.votes.map((vote) => vote.voterId), ['member-a', 'member-b']);
      final stored = await votesRepo.readVote('planned-google-sign-in');
      expect(stored?.voterIds, containsAll(['member-a', 'member-b']));
    });

    testWidgets('guest overlay does not restore a vote after sign-in unvote and sign-out', (
      tester,
    ) async {
      String? uid;
      final votesRepo = InMemoryFeatureVotesRepository(
        seed: [
          const FeatureVoteRecord(featureId: 'planned-google-sign-in', votes: 0, voterIds: []),
        ],
      );
      await pumpSheet(tester, votesRepo: votesRepo, memberId: () => uid);
      await revealVoteButton(tester, 'planned-google-sign-in');
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pumpAndSettle();
      expect(voteCount('planned-google-sign-in', '1'), findsOneWidget);

      uid = 'member-a';
      await tester.tap(find.byKey(const Key('vote_button_planned-native-store-apps')));
      await tester.pumpAndSettle();
      await revealVoteButton(tester, 'planned-google-sign-in');
      expect(
        find.descendant(
          of: find.byKey(const Key('vote_button_planned-google-sign-in')),
          matching: find.byIcon(Icons.thumb_up_alt_outlined),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pumpAndSettle();
      expect(VoteStorageService.instance.isFeatureVoted('planned-google-sign-in'), isFalse);

      uid = null;
      await tester.tap(find.byKey(const Key('vote_button_planned-native-store-apps')));
      await tester.pumpAndSettle();
      await revealVoteButton(tester, 'planned-google-sign-in');
      expect(
        find.descendant(
          of: find.byKey(const Key('vote_button_planned-google-sign-in')),
          matching: find.byIcon(Icons.thumb_up_alt_outlined),
        ),
        findsOneWidget,
      );
      expect(VoteStorageService.instance.isFeatureVoted('planned-google-sign-in'), isFalse);
    });

    testWidgets('old member write success does not replace the new member rollback baseline', (
      tester,
    ) async {
      var uid = 'member-a';
      final votesRepo = _HoldableFeatureVotesRepository(
        InMemoryFeatureVotesRepository(
          seed: [
            const FeatureVoteRecord(
              featureId: 'planned-google-sign-in',
              votes: 3,
              voterIds: ['member-a'],
            ),
          ],
        ),
      )..holdFeatureId = 'planned-google-sign-in';
      await pumpSheet(tester, votesRepo: votesRepo, memberId: () => uid);
      await revealVoteButton(tester, 'planned-google-sign-in');
      expect(voteCount('planned-google-sign-in', '3'), findsOneWidget);
      votesRepo.holdVotes = true;
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pump();
      expect(votesRepo.holds, hasLength(1));

      uid = 'member-b';
      await tester.tap(find.byKey(const Key('vote_button_planned-native-store-apps')));
      await tester.pumpAndSettle();
      await revealVoteButton(tester, 'planned-google-sign-in');
      expect(voteCount('planned-google-sign-in', '3'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('vote_button_planned-google-sign-in')),
          matching: find.byIcon(Icons.thumb_up_alt_outlined),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pump();
      votesRepo.holds.first.complete();
      await tester.pump();
      await tester.pump();
      expect(votesRepo.holds, hasLength(2));
      votesRepo.failNext = true;
      votesRepo.holds.last.complete();
      votesRepo.holdVotes = false;
      await tester.pumpAndSettle();
      expect(voteCount('planned-google-sign-in', '3'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('vote_button_planned-google-sign-in')),
          matching: find.byIcon(Icons.thumb_up_alt_outlined),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('vote_save_error_banner')), findsOneWidget);
    });

    testWidgets('signed-in missing remote record treats the first click as a vote', (tester) async {
      String? uid;
      final votesRepo = _RecordingFeatureVotesRepository(InMemoryFeatureVotesRepository());
      await pumpSheet(tester, votesRepo: votesRepo, memberId: () => uid);
      await revealVoteButton(tester, 'planned-google-sign-in');
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pumpAndSettle();
      expect(voteCount('planned-google-sign-in', '1'), findsOneWidget);
      expect(await votesRepo.readVote('planned-google-sign-in'), isNull);

      uid = 'member-a';
      await tester.tap(find.byKey(const Key('vote_button_planned-native-store-apps')));
      await tester.pumpAndSettle();
      await revealVoteButton(tester, 'planned-google-sign-in');
      expect(voteCount('planned-google-sign-in', '0'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('vote_button_planned-google-sign-in')),
          matching: find.byIcon(Icons.thumb_up_alt_outlined),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pumpAndSettle();
      expect(voteCount('planned-google-sign-in', '1'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('vote_button_planned-google-sign-in')),
          matching: find.byIcon(Icons.thumb_up),
        ),
        findsOneWidget,
      );
      expect(votesRepo.votes.last.wantVoted, isTrue);
      expect(votesRepo.votes.last.voterId, 'member-a');
    });

    testWidgets('accepted vote is not treated as a complete snapshot when hydration never lands', (
      tester,
    ) async {
      var uid = 'member-a';
      final votesRepo = _ListFailVoteOkFeatureVotesRepository(InMemoryFeatureVotesRepository());
      await pumpSheet(
        tester,
        votesRepo: votesRepo,
        votingRepo: _TalliedCatalogVotingRepository(),
        memberId: () => uid,
      );
      await revealVoteButton(tester, 'planned-native-store-apps');
      expect(voteCount('planned-native-store-apps', '4'), findsOneWidget);

      await revealVoteButton(tester, 'planned-google-sign-in');
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pumpAndSettle();
      expect(voteCount('planned-google-sign-in', '5'), findsOneWidget);

      uid = 'member-b';
      await revealVoteButton(tester, 'planned-native-store-apps');
      await tester.tap(find.byKey(const Key('vote_button_planned-native-store-apps')));
      await tester.pumpAndSettle();
      expect(voteCount('planned-native-store-apps', '5'), findsOneWidget);
      expect(voteCount('planned-native-store-apps', '1'), findsNothing);
    });

    testWidgets('identity change clears previous member pending overlays and refreshes votes', (
      tester,
    ) async {
      var uid = 'member-a';
      final votesRepo = _HoldableFeatureVotesRepository(
        InMemoryFeatureVotesRepository(
          seed: [
            const FeatureVoteRecord(
              featureId: 'planned-google-sign-in',
              votes: 1,
              voterIds: ['seed-member'],
            ),
          ],
        ),
      )..holdFeatureId = 'planned-google-sign-in';
      await pumpSheet(tester, votesRepo: votesRepo, memberId: () => uid);
      await revealVoteButton(tester, 'planned-google-sign-in');
      votesRepo.holdVotes = true;
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pump();
      expect(voteCount('planned-google-sign-in', '2'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('vote_button_planned-google-sign-in')),
          matching: find.byIcon(Icons.thumb_up),
        ),
        findsOneWidget,
      );

      uid = 'member-b';
      await tester.tap(find.byKey(const Key('vote_button_planned-native-store-apps')));
      await tester.pumpAndSettle();
      await revealVoteButton(tester, 'planned-google-sign-in');
      expect(voteCount('planned-google-sign-in', '1'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('vote_button_planned-google-sign-in')),
          matching: find.byIcon(Icons.thumb_up_alt_outlined),
        ),
        findsOneWidget,
      );
      votesRepo.holds.first.complete();
      votesRepo.holdVotes = false;
      await tester.pumpAndSettle();
      expect(voteCount('planned-google-sign-in', '1'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('vote_button_planned-google-sign-in')),
          matching: find.byIcon(Icons.thumb_up_alt_outlined),
        ),
        findsOneWidget,
      );
    });

    test('live Firestore vote returns the persisted record after readback', () async {
      final repo = FirestoreFeatureVotesRepository(customFirestore: FakeFirebaseFirestore());
      final record = await repo.vote(
        featureId: 'planned-google-sign-in',
        voterId: 'tester',
        wantVoted: true,
      );
      expect(record.votes, 1);
      expect(record.voterIds, ['tester']);
      expect(record.updatedAt, isNotNull);
    });

    test('live Firestore vote falls back to the committed tally when readback throws', () async {
      final repo = _ThrowingReadbackFirestoreRepository(FakeFirebaseFirestore());
      final record = await repo.vote(
        featureId: 'planned-google-sign-in',
        voterId: 'tester',
        wantVoted: true,
      );
      expect(record.votes, 1);
      expect(record.voterIds, ['tester']);
    });

    test(
      'live Firestore vote falls back to the committed tally when readback is missing',
      () async {
        final repo = _NullReadbackFirestoreRepository(FakeFirebaseFirestore());
        final record = await repo.vote(
          featureId: 'planned-google-sign-in',
          voterId: 'tester',
          wantVoted: true,
        );
        expect(record.votes, 1);
        expect(record.voterIds, ['tester']);
      },
    );

    test('stalled Firestore readback times out and does not block the next vote', () async {
      final repo = _StalledReadbackFirestoreRepository(
        FakeFirebaseFirestore(),
        readbackTimeout: const Duration(milliseconds: 40),
      );
      final first = await repo
          .vote(featureId: 'planned-google-sign-in', voterId: 'tester', wantVoted: true)
          .timeout(const Duration(seconds: 2));
      expect(first.votes, 1);
      expect(first.voterIds, ['tester']);
      final second = await repo
          .vote(featureId: 'planned-google-sign-in', voterId: 'tester', wantVoted: false)
          .timeout(const Duration(seconds: 2));
      expect(second.votes, 0);
      expect(second.voterIds, isEmpty);
    });

    testWidgets('write queue releases after commit without waiting for hydration', (tester) async {
      final votesRepo = _HoldableFeatureVotesRepository(
        InMemoryFeatureVotesRepository(
          seed: [
            const FeatureVoteRecord(
              featureId: 'planned-google-sign-in',
              votes: 1,
              voterIds: ['member-a'],
            ),
          ],
        ),
      );
      await pumpSheet(tester, votesRepo: votesRepo);
      await revealVoteButton(tester, 'planned-google-sign-in');
      votesRepo.holdList = Completer<void>();
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pump();
      await tester.pump();
      expect(votesRepo.votes, hasLength(1));
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pump();
      await tester.pump();
      expect(votesRepo.votes.map((vote) => vote.wantVoted), [true, false]);
      votesRepo.holdList!.complete();
      await tester.pumpAndSettle();
      expect(voteCount('planned-google-sign-in', '1'), findsOneWidget);
    });
  });
}

class _TalliedCatalogVotingRepository extends InMemoryFeatureVotingRepository {
  @override
  List<VotableFeatureItem> loadInitialFeatures() => [
    for (final item in super.loadInitialFeatures()) item.copyWith(votes: 4),
  ];
}

class _ListFailVoteOkFeatureVotesRepository implements FeatureVotesRepository {
  _ListFailVoteOkFeatureVotesRepository(this._inner);

  final FeatureVotesRepository _inner;

  @override
  Future<List<FeatureVoteRecord>> listVotes() async => throw StateError('hydrate failed');

  @override
  Future<FeatureVoteRecord?> readVote(String featureId) => _inner.readVote(featureId);

  @override
  Future<FeatureVoteRecord> vote({
    required String featureId,
    required String voterId,
    required bool wantVoted,
  }) => _inner.vote(featureId: featureId, voterId: voterId, wantVoted: wantVoted);

  @override
  Future<FeatureVotesChecksum> aggregateChecksum() async => throw StateError('hydrate failed');
}

class _HydrateAndWriteFailFeatureVotesRepository implements FeatureVotesRepository {
  @override
  Future<List<FeatureVoteRecord>> listVotes() async => throw StateError('hydrate failed');

  @override
  Future<FeatureVoteRecord?> readVote(String featureId) async => null;

  @override
  Future<FeatureVoteRecord> vote({
    required String featureId,
    required String voterId,
    required bool wantVoted,
  }) async => throw StateError('vote failed for $featureId');

  @override
  Future<FeatureVotesChecksum> aggregateChecksum() async => throw StateError('hydrate failed');
}

class _HoldThenFailFeatureVotesRepository implements FeatureVotesRepository {
  _HoldThenFailFeatureVotesRepository(this._inner);

  final FeatureVotesRepository _inner;
  final holds = <Completer<void>>[];
  final queuedWantVoted = <bool>[];

  @override
  Future<List<FeatureVoteRecord>> listVotes() => _inner.listVotes();

  @override
  Future<FeatureVoteRecord?> readVote(String featureId) => _inner.readVote(featureId);

  @override
  Future<FeatureVoteRecord> vote({
    required String featureId,
    required String voterId,
    required bool wantVoted,
  }) async {
    queuedWantVoted.add(wantVoted);
    final hold = Completer<void>();
    holds.add(hold);
    await hold.future;
    throw StateError('vote failed for $featureId');
  }

  @override
  Future<FeatureVotesChecksum> aggregateChecksum() => _inner.aggregateChecksum();
}

class _SucceedThenFailFeatureVotesRepository implements FeatureVotesRepository {
  _SucceedThenFailFeatureVotesRepository(this._inner);

  final FeatureVotesRepository _inner;
  Completer<void>? holdList;
  var failNext = false;

  @override
  Future<List<FeatureVoteRecord>> listVotes() async {
    final hold = holdList;
    if (hold != null) await hold.future;
    return _inner.listVotes();
  }

  @override
  Future<FeatureVoteRecord?> readVote(String featureId) => _inner.readVote(featureId);

  @override
  Future<FeatureVoteRecord> vote({
    required String featureId,
    required String voterId,
    required bool wantVoted,
  }) async {
    if (failNext) throw StateError('vote failed for $featureId');
    final record = await _inner.vote(featureId: featureId, voterId: voterId, wantVoted: wantVoted);
    return FeatureVoteRecord(
      featureId: record.featureId,
      votes: 6,
      voterIds: record.voterIds,
      updatedAt: record.updatedAt,
    );
  }

  @override
  Future<FeatureVotesChecksum> aggregateChecksum() => _inner.aggregateChecksum();
}

class _HoldableFeatureVotesRepository implements FeatureVotesRepository {
  _HoldableFeatureVotesRepository(this._inner);

  final FeatureVotesRepository _inner;
  Completer<void>? holdList;
  var holdVotes = false;
  var failNext = false;
  String? holdFeatureId;
  final holds = <Completer<void>>[];
  final votes = <({String featureId, String voterId, bool wantVoted})>[];

  @override
  Future<List<FeatureVoteRecord>> listVotes() async {
    final hold = holdList;
    if (hold != null) await hold.future;
    return _inner.listVotes();
  }

  @override
  Future<FeatureVoteRecord?> readVote(String featureId) => _inner.readVote(featureId);

  @override
  Future<FeatureVoteRecord> vote({
    required String featureId,
    required String voterId,
    required bool wantVoted,
  }) async {
    if (holdVotes && (holdFeatureId == null || holdFeatureId == featureId)) {
      final hold = Completer<void>();
      holds.add(hold);
      await hold.future;
    }
    votes.add((featureId: featureId, voterId: voterId, wantVoted: wantVoted));
    if (failNext) {
      failNext = false;
      throw StateError('vote failed for $featureId');
    }
    return _inner.vote(featureId: featureId, voterId: voterId, wantVoted: wantVoted);
  }

  @override
  Future<FeatureVotesChecksum> aggregateChecksum() => _inner.aggregateChecksum();
}

class _RecordingFeatureVotesRepository implements FeatureVotesRepository {
  _RecordingFeatureVotesRepository(this._inner);

  final FeatureVotesRepository _inner;
  final votes = <({String featureId, String voterId, bool wantVoted})>[];

  @override
  Future<List<FeatureVoteRecord>> listVotes() => _inner.listVotes();

  @override
  Future<FeatureVoteRecord?> readVote(String featureId) => _inner.readVote(featureId);

  @override
  Future<FeatureVoteRecord> vote({
    required String featureId,
    required String voterId,
    required bool wantVoted,
  }) {
    votes.add((featureId: featureId, voterId: voterId, wantVoted: wantVoted));
    return _inner.vote(featureId: featureId, voterId: voterId, wantVoted: wantVoted);
  }

  @override
  Future<FeatureVotesChecksum> aggregateChecksum() => _inner.aggregateChecksum();
}

class _ThrowingReadbackFirestoreRepository extends FirestoreFeatureVotesRepository {
  _ThrowingReadbackFirestoreRepository(FirebaseFirestore firestore)
    : super(customFirestore: firestore);

  @override
  Future<FeatureVoteRecord?> readVote(String featureId) async =>
      throw StateError('readback failed for $featureId');
}

class _NullReadbackFirestoreRepository extends FirestoreFeatureVotesRepository {
  _NullReadbackFirestoreRepository(FirebaseFirestore firestore) : super(customFirestore: firestore);

  @override
  Future<FeatureVoteRecord?> readVote(String featureId) async => null;
}

class _StalledReadbackFirestoreRepository extends FirestoreFeatureVotesRepository {
  _StalledReadbackFirestoreRepository(FirebaseFirestore firestore, {super.readbackTimeout})
    : super(customFirestore: firestore);

  @override
  Future<FeatureVoteRecord?> readVote(String featureId) => Completer<FeatureVoteRecord?>().future;
}
