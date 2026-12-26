import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/core/config/feature_votes_backend_mode.dart';
import 'package:refuge4serverpod/src/features/feedback/data/feature_votes_providers.dart';
import 'package:refuge4serverpod/src/features/feedback/data/firestore_feature_votes_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/data/powersync_feature_votes_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/domain/feature_votes_repository.dart';

void main() {
  group('BackendMode feature flag', () {
    test('defaults to Firestore when unset', () {
      expect(configuredFeatureVotesBackendMode, BackendMode.firestore);
      expect(
        resolveFeatureVotesBackendMode(define: '', isProduction: false),
        BackendMode.firestore,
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
    test('defaults to the Firestore adapter', () {
      final container = ProviderContainer();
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

  test('unavailable Firestore is not reported as an empty vote set', () async {
    final repo = FirestoreFeatureVotesRepository();
    await expectLater(repo.listVotes(), throwsStateError);
    await expectLater(repo.readVote('planned-native-store-apps'), throwsStateError);
    await expectLater(repo.aggregateChecksum(), throwsStateError);
  });
}
