import 'dart:collection';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/core/config/feature_votes_backend_mode.dart';
import 'package:refuge4serverpod/src/features/feedback/data/firestore_feature_votes_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/data/powersync_feature_votes_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/domain/feature_votes_repository.dart';

import 'feature_votes_checksum_support.dart';

void main() {
  group('Option B FeatureVotes checksum harness', () {
    test('production resolves feature votes to Firestore', () {
      expect(
        resolveFeatureVotesBackendMode(define: 'powersync', isProduction: true),
        BackendMode.firestore,
      );
      expect(
        resolveFeatureVotesBackendMode(define: '', isProduction: false),
        BackendMode.firestore,
      );
    });

    test('identical vote sequences produce matching 3-aggregate checksums', () async {
      final firestore = FirestoreFeatureVotesRepository(customFirestore: FakeFirebaseFirestore());
      final firestoreReplay = await replayFeatureVoteSequence(firestore);

      final stamps = Queue<DateTime>.of(firestoreReplay.mutationTimes);
      final powersync = PowerSyncFeatureVotesRepository(
        clock: () => stamps.isEmpty ? DateTime.now().toUtc() : stamps.removeFirst(),
      );
      final powersyncReplay = await replayFeatureVoteSequence(powersync);

      expect(powersyncReplay.checksums, hasLength(firestoreReplay.checksums.length));
      expect(stamps, isEmpty);

      for (var i = 0; i < firestoreReplay.checksums.length; i++) {
        final left = firestoreReplay.checksums[i];
        final right = powersyncReplay.checksums[i];
        expect(left.matches(right), isTrue, reason: 'step $i checksums diverged');
        expect(featureVotesChecksumDigest(left), featureVotesChecksumDigest(right));
        expect(left.totalVotes, right.totalVotes);
        expect(left.distinctVoters, right.distinctVoters);
      }

      final finalChecksum = firestoreReplay.checksums.last;
      expect(finalChecksum.totalVotes, 2);
      expect(finalChecksum.distinctVoters, 2);
      expect(finalChecksum.latestUpdatedAt, isNotNull);
    });

    test('detects a totalVotes mismatch', () {
      const left = FeatureVotesChecksum(totalVotes: 3, distinctVoters: 2, latestUpdatedAt: null);
      const right = FeatureVotesChecksum(totalVotes: 4, distinctVoters: 2, latestUpdatedAt: null);
      expect(left.matches(right), isFalse);
      expect(featureVotesChecksumDigest(left), isNot(featureVotesChecksumDigest(right)));
    });

    test('detects a distinctVoters mismatch', () {
      const left = FeatureVotesChecksum(totalVotes: 3, distinctVoters: 2, latestUpdatedAt: null);
      const right = FeatureVotesChecksum(totalVotes: 3, distinctVoters: 3, latestUpdatedAt: null);
      expect(left.matches(right), isFalse);
      expect(featureVotesChecksumDigest(left), isNot(featureVotesChecksumDigest(right)));
    });

    test('detects a latestUpdatedAt mismatch', () {
      final left = FeatureVotesChecksum(
        totalVotes: 3,
        distinctVoters: 2,
        latestUpdatedAt: DateTime.utc(2026, 12, 26, 10),
      );
      final right = FeatureVotesChecksum(
        totalVotes: 3,
        distinctVoters: 2,
        latestUpdatedAt: DateTime.utc(2026, 12, 26, 11),
      );
      expect(left.matches(right), isFalse);
      expect(featureVotesChecksumDigest(left), isNot(featureVotesChecksumDigest(right)));
    });

    test('records a timestamp for every changed vote even when clocks repeat', () async {
      final repeated = DateTime.utc(2026, 12, 26, 10);
      final later = DateTime.utc(2026, 12, 26, 11);
      final stamps = Queue<DateTime>.of([repeated, repeated, later]);
      final repo = PowerSyncFeatureVotesRepository(clock: () => stamps.removeFirst());
      final replay = await replayFeatureVoteSequence(
        repo,
        steps: const [
          FeatureVoteStep(
            featureId: 'planned-google-sign-in',
            voterId: 'member-a',
            wantVoted: true,
          ),
          FeatureVoteStep(
            featureId: 'planned-google-sign-in',
            voterId: 'member-b',
            wantVoted: true,
          ),
          FeatureVoteStep(
            featureId: 'planned-google-sign-in',
            voterId: 'member-a',
            wantVoted: true,
          ),
          FeatureVoteStep(
            featureId: 'planned-native-store-apps',
            voterId: 'member-c',
            wantVoted: true,
          ),
        ],
      );

      expect(replay.mutationTimes, [repeated, repeated, later]);
      expect(stamps, isEmpty);
    });

    test('UTC and local timestamps of the same instant do not false-mismatch', () {
      final utc = DateTime.utc(2026, 12, 26, 17, 43);
      final local = utc.toLocal();
      final utcChecksum = FeatureVotesChecksum(
        totalVotes: 2,
        distinctVoters: 2,
        latestUpdatedAt: utc,
      );
      final localChecksum = FeatureVotesChecksum(
        totalVotes: 2,
        distinctVoters: 2,
        latestUpdatedAt: local,
      );
      expect(utc.isAtSameMomentAs(local), isTrue);
      expect(utcChecksum.matches(localChecksum), isTrue);
      expect(featureVotesChecksumDigest(utcChecksum), featureVotesChecksumDigest(localChecksum));

      final mixedRecords = checksumFeatureVotes([
        FeatureVoteRecord(
          featureId: 'planned-google-sign-in',
          votes: 1,
          voterIds: const ['member-a'],
          updatedAt: utc,
        ),
        FeatureVoteRecord(
          featureId: 'planned-native-store-apps',
          votes: 1,
          voterIds: const ['member-b'],
          updatedAt: local,
        ),
      ]);
      expect(mixedRecords.latestUpdatedAt, isNotNull);
      expect(utcChecksum.matches(mixedRecords), isTrue);
      expect(featureVotesChecksumDigest(utcChecksum), featureVotesChecksumDigest(mixedRecords));
    });
  });
}
