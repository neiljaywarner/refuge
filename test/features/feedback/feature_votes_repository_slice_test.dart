import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/core/config/feature_votes_backend_mode.dart';
import 'package:refuge4serverpod/src/features/feedback/data/feature_votes_providers.dart';
import 'package:refuge4serverpod/src/features/feedback/data/feature_voting_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/data/firestore_feature_votes_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/data/powersync_feature_votes_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/data/vote_storage_service.dart';
import 'package:refuge4serverpod/src/features/feedback/domain/feature_votes_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/domain/feedback_and_voting_models.dart';
import 'package:refuge4serverpod/src/features/reflections/data/posts_sync_providers.dart';
import 'package:refuge4serverpod/src/features/feedback/presentation/refuge_feedback_and_voting_sheet.dart';

void main() {
  group('BackendMode feature flag', () {
    test('defaults to Firestore when unset', () {
      expect(
        resolveFeatureVotesBackendMode(define: '', isProduction: false),
        BackendMode.firestore,
      );
      expect(
        resolveFeatureVotesBackendMode(define: 'firestore', isProduction: false),
        BackendMode.firestore,
      );
    });

    test('compile-time define resolves through the same helper as runtime config', () {
      expect(
        configuredFeatureVotesBackendMode(isProduction: false),
        resolveFeatureVotesBackendMode(define: kFeatureVotesBackendDefine, isProduction: false),
      );
    });

    test('production always resolves to Firestore', () {
      expect(
        resolveFeatureVotesBackendMode(define: 'powersync', isProduction: true),
        BackendMode.firestore,
      );
      expect(
        resolveFeatureVotesBackendMode(define: 'firestore', isProduction: true),
        BackendMode.firestore,
      );
    });

    test('explicit powersync is allowed only off production', () {
      expect(
        resolveFeatureVotesBackendMode(define: 'powersync', isProduction: false),
        BackendMode.powersync,
      );
      expect(
        resolveFeatureVotesBackendMode(define: 'POWERSYNC', isProduction: false),
        BackendMode.powersync,
      );
    });
  });

  group('FeatureVotesRepository contract', () {
    late FeatureVotesRepository fake;

    setUp(() {
      fake = InMemoryFeatureVotesRepository(
        seed: [
          FeatureVoteRecord(
            featureId: 'planned-native-store-apps',
            votes: 2,
            voterIds: const ['member-a', 'member-b'],
            updatedAt: DateTime.utc(2026, 12, 1, 12),
          ),
          FeatureVoteRecord(
            featureId: 'planned-google-sign-in',
            votes: 1,
            voterIds: const ['member-a'],
            updatedAt: DateTime.utc(2026, 12, 2, 8),
          ),
        ],
        clock: () => DateTime.utc(2026, 12, 26, 10),
      );
    });

    test('lists and reads seeded votes', () async {
      final listed = await fake.listVotes();
      expect(listed, hasLength(2));
      final read = await fake.readVote('planned-native-store-apps');
      expect(read?.votes, 2);
      expect(read?.voterIds, ['member-a', 'member-b']);
      expect(await fake.readVote('missing-feature'), isNull);
    });

    test('vote toggle updates tallies without double counting', () async {
      final up = await fake.vote(
        featureId: 'planned-google-sign-in',
        voterId: 'member-b',
        wantVoted: true,
      );
      expect(up.votes, 2);
      expect(up.voterIds, containsAll(['member-a', 'member-b']));

      final again = await fake.vote(
        featureId: 'planned-google-sign-in',
        voterId: 'member-b',
        wantVoted: true,
      );
      expect(again.votes, 2);

      final down = await fake.vote(
        featureId: 'planned-google-sign-in',
        voterId: 'member-b',
        wantVoted: false,
      );
      expect(down.votes, 1);
      expect(down.voterIds, ['member-a']);
    });

    test('aggregate checksum reports totalVotes, distinctVoters, latestUpdatedAt', () async {
      final checksum = await fake.aggregateChecksum();
      expect(checksum.totalVotes, 3);
      expect(checksum.distinctVoters, 2);
      expect(checksum.latestUpdatedAt, DateTime.utc(2026, 12, 2, 8));
    });
  });

  group('checksum helper', () {
    test('empty records produce a zero checksum', () {
      final checksum = checksumFeatureVotes(const []);
      expect(checksum.totalVotes, 0);
      expect(checksum.distinctVoters, 0);
      expect(checksum.latestUpdatedAt, isNull);
    });

    test('matches across adapters when aggregates agree', () {
      final left = checksumFeatureVotes([
        FeatureVoteRecord(
          featureId: 'a',
          votes: 1,
          voterIds: const ['u1'],
          updatedAt: DateTime.utc(2026, 1, 1),
        ),
      ]);
      final right = checksumFeatureVotes([
        FeatureVoteRecord(
          featureId: 'a',
          votes: 1,
          voterIds: const ['u1'],
          updatedAt: DateTime.utc(2026, 1, 1),
        ),
      ]);
      expect(left.matches(right), isTrue);
    });

    test('matches UTC and local timestamps that represent the same instant', () {
      final utc = DateTime.utc(2026, 12, 2, 8);
      final local = utc.toLocal();
      const left = FeatureVotesChecksum(totalVotes: 1, distinctVoters: 1, latestUpdatedAt: null);
      final utcChecksum = FeatureVotesChecksum(
        totalVotes: 1,
        distinctVoters: 1,
        latestUpdatedAt: utc,
      );
      final localChecksum = FeatureVotesChecksum(
        totalVotes: 1,
        distinctVoters: 1,
        latestUpdatedAt: local,
      );
      expect(left.matches(const FeatureVotesChecksum(totalVotes: 1, distinctVoters: 1)), isTrue);
      expect(utcChecksum.matches(localChecksum), isTrue);
      expect(utcChecksum.matches(left), isFalse);
    });
  });

  group('missing-document unvote parity', () {
    Future<void> expectZeroUnvoteWithoutCreating(FeatureVotesRepository repo) async {
      final result = await repo.vote(
        featureId: 'missing-feature',
        voterId: 'tester',
        wantVoted: false,
      );
      expect(result.featureId, 'missing-feature');
      expect(result.votes, 0);
      expect(result.voterIds, isEmpty);
      expect(await repo.readVote('missing-feature'), isNull);
      expect(await repo.listVotes(), isEmpty);
    }

    test('in-memory adapter returns a zero-vote record without storing a document', () async {
      await expectZeroUnvoteWithoutCreating(InMemoryFeatureVotesRepository());
    });

    test('PowerSync stub returns a zero-vote record without storing a document', () async {
      await expectZeroUnvoteWithoutCreating(PowerSyncFeatureVotesRepository());
    });

    test('Firestore seed adapter returns a zero-vote record without storing a document', () async {
      await expectZeroUnvoteWithoutCreating(FirestoreFeatureVotesRepository(seed: const []));
    });

    test('live Firestore adapter returns a zero-vote record without creating a document', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = FirestoreFeatureVotesRepository(customFirestore: firestore);
      await expectZeroUnvoteWithoutCreating(repo);
      final snap = await firestore.collection('feature_votes').doc('missing-feature').get();
      expect(snap.exists, isFalse);
    });

    test('live Firestore first vote writes catalog title, description, and stage', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = FirestoreFeatureVotesRepository(customFirestore: firestore);
      final catalog = kDefaultBelongVotableFeatures.firstWhere(
        (item) => item.id == 'planned-google-sign-in',
      );
      await repo.vote(featureId: catalog.id, voterId: 'tester', wantVoted: true);
      final data = (await firestore.collection('feature_votes').doc(catalog.id).get()).data();
      expect(data?['title'], catalog.title);
      expect(data?['description'], catalog.description);
      expect(data?['stage'], catalog.stage.name);
      expect(data?['votes'], 1);
    });
  });

  group('adapter contract', () {
    Future<void> exercise(FeatureVotesRepository repo) async {
      final listed = await repo.listVotes();
      expect(listed, isNotEmpty);
      final first = listed.first;
      final voted = await repo.vote(featureId: first.featureId, voterId: 'tester', wantVoted: true);
      expect(voted.voterIds, contains('tester'));
      final checksum = await repo.aggregateChecksum();
      expect(checksum.totalVotes, greaterThanOrEqualTo(voted.votes));
      expect(checksum.distinctVoters, greaterThanOrEqualTo(1));
    }

    test('Firestore adapter satisfies the contract with a deterministic seed', () async {
      final repo = FirestoreFeatureVotesRepository(
        seed: [
          FeatureVoteRecord(
            featureId: 'planned-native-store-apps',
            votes: 0,
            voterIds: const [],
            updatedAt: DateTime.utc(2026, 12, 1),
          ),
        ],
        clock: () => DateTime.utc(2026, 12, 26, 11),
      );
      await exercise(repo);
      expect(repo.collectionPath, 'feature_votes');
    });

    test('PowerSync stub satisfies the contract with a deterministic seed', () async {
      final repo = PowerSyncFeatureVotesRepository(
        seed: [
          FeatureVoteRecord(
            featureId: 'planned-native-store-apps',
            votes: 0,
            voterIds: const [],
            updatedAt: DateTime.utc(2026, 12, 1),
          ),
        ],
        clock: () => DateTime.utc(2026, 12, 26, 11),
      );
      await exercise(repo);
    });
  });

  group('feature votes provider', () {
    Matcher adapterFor(BackendMode mode) => switch (mode) {
      .firestore => isA<FirestoreFeatureVotesRepository>(),
      .powersync => isA<PowerSyncFeatureVotesRepository>(),
    };

    test('selects the adapter that matches the active backend mode', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final mode = container.read(backendModeProvider);
      expect(container.read(featureVotesRepositoryProvider), adapterFor(mode));
    });

    test('explicit Firestore override selects the Firestore adapter', () {
      final container = ProviderContainer(
        overrides: [backendModeProvider.overrideWithValue(BackendMode.firestore)],
      );
      addTearDown(container.dispose);
      expect(container.read(backendModeProvider), BackendMode.firestore);
      expect(
        container.read(featureVotesRepositoryProvider),
        isA<FirestoreFeatureVotesRepository>(),
      );
    });

    test('selects the PowerSync stub when BackendMode.powersync is set', () {
      final container = ProviderContainer(
        overrides: [backendModeProvider.overrideWithValue(BackendMode.powersync)],
      );
      addTearDown(container.dispose);
      expect(container.read(backendModeProvider), BackendMode.powersync);
      expect(
        container.read(featureVotesRepositoryProvider),
        isA<PowerSyncFeatureVotesRepository>(),
      );
    });

    test('PowerSync startup failure falls back to Firestore', () {
      refugePowerSyncStartupFailed = true;
      addTearDown(() => refugePowerSyncStartupFailed = false);
      final container = ProviderContainer(
        overrides: [backendModeProvider.overrideWithValue(BackendMode.powersync)],
      );
      addTearDown(container.dispose);
      expect(
        container.read(featureVotesRepositoryProvider),
        isA<FirestoreFeatureVotesRepository>(),
      );
    });

    test('production flavor keeps the Firestore adapter', () {
      final container = ProviderContainer(
        overrides: [appFlavorProvider.overrideWithValue(AppFlavor.prod)],
      );
      addTearDown(container.dispose);
      expect(container.read(backendModeProvider), BackendMode.firestore);
      expect(
        container.read(featureVotesRepositoryProvider),
        isA<FirestoreFeatureVotesRepository>(),
      );
    });
  });

  group('Belong 1.0 Feature Votes UI wiring', () {
    setUp(VoteStorageService.instance.clear);
    tearDown(VoteStorageService.instance.clear);

    Future<void> pumpSheet(
      WidgetTester tester, {
      required FeatureVotesRepository votesRepo,
      FeatureVotingRepository? votingRepo,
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
            featureVotesMemberIdProvider.overrideWithValue(() => 'tester'),
          ],
          child: const MaterialApp(home: Scaffold(body: RefugeFeedbackAndVotingSheet())),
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

    testWidgets('Firestore default adapter tallies render on the Belong 1.0 board', (tester) async {
      final votesRepo = FirestoreFeatureVotesRepository(
        seed: [
          const FeatureVoteRecord(
            featureId: 'planned-native-store-apps',
            votes: 2,
            voterIds: ['member-a', 'member-b'],
          ),
        ],
      );
      await pumpSheet(tester, votesRepo: votesRepo);
      expect(find.text('Belong Roadmap & Feedback'), findsOneWidget);
      expect(find.text('Vote on Features'), findsOneWidget);
      await tester.dragUntilVisible(
        find.byKey(const Key('vote_button_planned-native-store-apps')),
        find.byType(ListView).first,
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('vote_button_planned-native-store-apps')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('PowerSync override tallies render with the same Belong 1.0 board', (tester) async {
      final votesRepo = PowerSyncFeatureVotesRepository(
        seed: [
          const FeatureVoteRecord(
            featureId: 'planned-native-store-apps',
            votes: 2,
            voterIds: ['member-a', 'member-b'],
          ),
        ],
      );
      await pumpSheet(tester, votesRepo: votesRepo);
      expect(find.text('Belong Roadmap & Feedback'), findsOneWidget);
      await tester.dragUntilVisible(
        find.byKey(const Key('vote_button_planned-native-store-apps')),
        find.byType(ListView).first,
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('vote_button_planned-native-store-apps')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('vote tap persists through the overridden FeatureVotesRepository', (tester) async {
      final votesRepo = _RecordingFeatureVotesRepository(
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
      await tester.dragUntilVisible(
        find.byKey(const Key('vote_button_planned-google-sign-in')),
        find.byType(ListView).first,
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pumpAndSettle();
      expect(votesRepo.votes, isNotEmpty);
      expect(votesRepo.votes.last.featureId, 'planned-google-sign-in');
      expect(votesRepo.votes.last.voterId, 'tester');
      expect(votesRepo.votes.last.wantVoted, isTrue);
      expect(
        find.descendant(
          of: find.byKey(const Key('vote_button_planned-google-sign-in')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('empty PowerSync list replaces catalog tallies instead of keeping them', (
      tester,
    ) async {
      await pumpSheet(
        tester,
        votesRepo: PowerSyncFeatureVotesRepository(),
        votingRepo: _TalliedCatalogVotingRepository(),
      );
      await revealVoteButton(tester, 'planned-native-store-apps');
      expect(
        find.descendant(
          of: find.byKey(const Key('vote_button_planned-native-store-apps')),
          matching: find.text('0'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('pending vote survives another feature save hydration', (tester) async {
      final inner = InMemoryFeatureVotesRepository(
        seed: [
          const FeatureVoteRecord(
            featureId: 'planned-google-sign-in',
            votes: 1,
            voterIds: ['member-a'],
          ),
          const FeatureVoteRecord(
            featureId: 'planned-native-store-apps',
            votes: 1,
            voterIds: ['member-a'],
          ),
        ],
      );
      final votesRepo = _HoldableFeatureVotesRepository(inner);
      await pumpSheet(tester, votesRepo: votesRepo);
      await revealVoteButton(tester, 'planned-google-sign-in');
      await revealVoteButton(tester, 'planned-native-store-apps');
      votesRepo.holdList = Completer<void>();
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('vote_button_planned-native-store-apps')));
      await tester.pump();
      votesRepo.holdList!.complete();
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('vote_button_planned-native-store-apps')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('save failure rolls back only the failed feature', (tester) async {
      final votesRepo = _SelectiveFailFeatureVotesRepository(
        InMemoryFeatureVotesRepository(
          seed: [
            const FeatureVoteRecord(
              featureId: 'planned-google-sign-in',
              votes: 1,
              voterIds: ['member-a'],
            ),
            const FeatureVoteRecord(
              featureId: 'planned-native-store-apps',
              votes: 1,
              voterIds: ['member-a'],
            ),
          ],
        ),
        failFeatureId: 'planned-google-sign-in',
      );
      await pumpSheet(tester, votesRepo: votesRepo);
      await revealVoteButton(tester, 'planned-google-sign-in');
      await revealVoteButton(tester, 'planned-native-store-apps');
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('vote_button_planned-native-store-apps')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('vote_button_planned-google-sign-in')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('vote_button_planned-native-store-apps')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('rapid on/off taps serialize writes for the same feature', (tester) async {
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
      votesRepo.holdVote = Completer<void>();
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('vote_button_planned-google-sign-in')));
      await tester.pump();
      votesRepo.holdVote!.complete();
      await tester.pumpAndSettle();
      expect(votesRepo.votes.map((vote) => vote.wantVoted), [true, false]);
      expect(
        find.descendant(
          of: find.byKey(const Key('vote_button_planned-google-sign-in')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
      final stored = await votesRepo.readVote('planned-google-sign-in');
      expect(stored?.voterIds, isNot(contains('tester')));
    });
  });

  test('unavailable Firestore is not reported as an empty vote set', () async {
    final repo = FirestoreFeatureVotesRepository();
    await expectLater(repo.listVotes(), throwsStateError);
    await expectLater(repo.readVote('planned-native-store-apps'), throwsStateError);
    await expectLater(repo.aggregateChecksum(), throwsStateError);
  });
}

class _TalliedCatalogVotingRepository extends InMemoryFeatureVotingRepository {
  @override
  List<VotableFeatureItem> loadInitialFeatures() => [
    for (final item in super.loadInitialFeatures()) item.copyWith(votes: 4),
  ];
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

class _HoldableFeatureVotesRepository implements FeatureVotesRepository {
  _HoldableFeatureVotesRepository(this._inner);

  final FeatureVotesRepository _inner;
  Completer<void>? holdList;
  Completer<void>? holdVote;
  final votes = <({String featureId, String voterId, bool wantVoted})>[];
  var _voteCalls = 0;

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
    _voteCalls++;
    final hold = holdVote;
    if (_voteCalls == 1 && hold != null) await hold.future;
    votes.add((featureId: featureId, voterId: voterId, wantVoted: wantVoted));
    return _inner.vote(featureId: featureId, voterId: voterId, wantVoted: wantVoted);
  }

  @override
  Future<FeatureVotesChecksum> aggregateChecksum() => _inner.aggregateChecksum();
}

class _SelectiveFailFeatureVotesRepository implements FeatureVotesRepository {
  _SelectiveFailFeatureVotesRepository(this._inner, {required this.failFeatureId});

  final FeatureVotesRepository _inner;
  final String failFeatureId;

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
    if (featureId == failFeatureId) {
      throw StateError('vote failed for $featureId');
    }
    return _inner.vote(featureId: featureId, voterId: voterId, wantVoted: wantVoted);
  }

  @override
  Future<FeatureVotesChecksum> aggregateChecksum() => _inner.aggregateChecksum();
}
