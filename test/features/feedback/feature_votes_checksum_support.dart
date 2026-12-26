import 'package:refuge4serverpod/src/features/feedback/domain/feature_votes_repository.dart';

/// One vote intent replayed against Firestore and PowerSync adapters.
class const FeatureVoteStep({
  required final String featureId,
  required final String voterId,
  required final bool wantVoted,
});

/// Shared create / upvote / toggle / remove / multi-member sequence.
const kFeatureVotesParitySequence = <FeatureVoteStep>[
  FeatureVoteStep(featureId: 'planned-google-sign-in', voterId: 'member-a', wantVoted: true),
  FeatureVoteStep(featureId: 'planned-google-sign-in', voterId: 'member-b', wantVoted: true),
  FeatureVoteStep(featureId: 'planned-google-sign-in', voterId: 'member-a', wantVoted: true),
  FeatureVoteStep(featureId: 'planned-google-sign-in', voterId: 'member-a', wantVoted: false),
  FeatureVoteStep(featureId: 'planned-native-store-apps', voterId: 'member-a', wantVoted: true),
  FeatureVoteStep(featureId: 'planned-native-store-apps', voterId: 'member-c', wantVoted: true),
  FeatureVoteStep(featureId: 'planned-google-sign-in', voterId: 'member-b', wantVoted: false),
];

/// Canonical 3-aggregate digest. Timestamps normalize to UTC so offsets match.
String featureVotesChecksumDigest(FeatureVotesChecksum checksum) {
  final stamp = checksum.latestUpdatedAt?.toUtc().toIso8601String() ?? '';
  return '${checksum.totalVotes}|${checksum.distinctVoters}|$stamp';
}

/// Checksums captured after the empty start and after every replayed step.
class const FeatureVotesReplay({
  required final List<FeatureVotesChecksum> checksums,
  required final List<DateTime> mutationTimes,
});

/// Replays [steps] and records checksums plus timestamps from mutating votes.
Future<FeatureVotesReplay> replayFeatureVoteSequence(
  FeatureVotesRepository repo, {
  List<FeatureVoteStep> steps = kFeatureVotesParitySequence,
}) async {
  final checksums = <FeatureVotesChecksum>[await repo.aggregateChecksum()];
  final mutationTimes = <DateTime>[];
  for (final step in steps) {
    final before = await repo.readVote(step.featureId);
    final after = await repo.vote(
      featureId: step.featureId,
      voterId: step.voterId,
      wantVoted: step.wantVoted,
    );
    final stamp = after.updatedAt;
    final previous = before?.updatedAt;
    if (stamp != null && (previous == null || !stamp.isAtSameMomentAs(previous))) {
      mutationTimes.add(stamp);
    }
    checksums.add(await repo.aggregateChecksum());
  }
  return .new(checksums: checksums, mutationTimes: mutationTimes);
}
