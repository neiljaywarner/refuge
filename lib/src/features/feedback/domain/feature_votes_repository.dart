import 'vote_tally.dart';

/// One `feature_votes` document, independent of the backing store.
class const FeatureVoteRecord({
  required final String featureId,
  required final int votes,
  required final List<String> voterIds,
  final DateTime? updatedAt,
});

/// Three aggregates `belong-qa` can compare before flipping backends.
class const FeatureVotesChecksum({
  required final int totalVotes,
  required final int distinctVoters,
  final DateTime? latestUpdatedAt,
}) {
  /// True when all three aggregates match [other].
  ///
  /// Non-null [latestUpdatedAt] values compare with [DateTime.isAtSameMomentAs]
  /// so UTC and local representations of the same instant pass parity checks.
  /// Null matches only null.
  bool matches(FeatureVotesChecksum other) {
    final left = latestUpdatedAt;
    final right = other.latestUpdatedAt;
    final sameInstant = switch ((left, right)) {
      (null, null) => true,
      (final DateTime a, final DateTime b) => a.isAtSameMomentAs(b),
      _ => false,
    };
    return totalVotes == other.totalVotes && distinctVoters == other.distinctVoters && sameInstant;
  }
}

/// Builds the 3-aggregate checksum used for Firestore vs PowerSync parity.
FeatureVotesChecksum checksumFeatureVotes(Iterable<FeatureVoteRecord> records) {
  var totalVotes = 0;
  final voters = <String>{};
  DateTime? latestUpdatedAt;
  for (final record in records) {
    totalVotes += record.votes;
    voters.addAll(record.voterIds);
    final updatedAt = record.updatedAt;
    if (updatedAt != null && (latestUpdatedAt == null || updatedAt.isAfter(latestUpdatedAt))) {
      latestUpdatedAt = updatedAt;
    }
  }
  return .new(
    totalVotes: totalVotes,
    distinctVoters: voters.length,
    latestUpdatedAt: latestUpdatedAt,
  );
}

/// Tenant-neutral read/list/vote boundary for community feature votes.
abstract interface class FeatureVotesRepository {
  Future<List<FeatureVoteRecord>> listVotes();

  Future<FeatureVoteRecord?> readVote(String featureId);

  Future<FeatureVoteRecord> vote({
    required String featureId,
    required String voterId,
    required bool wantVoted,
  });

  Future<FeatureVotesChecksum> aggregateChecksum();
}

/// Deterministic in-memory adapter used by tests and the PowerSync stub.
class InMemoryFeatureVotesRepository implements FeatureVotesRepository {
  InMemoryFeatureVotesRepository({
    List<FeatureVoteRecord> seed = const [],
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    for (final record in seed) {
      _records[record.featureId] = record;
    }
  }

  final DateTime Function() _clock;
  final Map<String, FeatureVoteRecord> _records = {};

  @override
  Future<List<FeatureVoteRecord>> listVotes() async => _records.values.toList(growable: false);

  @override
  Future<FeatureVoteRecord?> readVote(String featureId) async => _records[featureId];

  @override
  Future<FeatureVoteRecord> vote({
    required String featureId,
    required String voterId,
    required bool wantVoted,
  }) async {
    final existing =
        _records[featureId] ??
        FeatureVoteRecord(featureId: featureId, votes: 0, voterIds: const []);
    final tally = applyMemberVote(
      votes: existing.votes,
      voterIds: existing.voterIds,
      uid: voterId,
      wantVoted: wantVoted,
    );
    if (!tally.changed) return existing;
    final next = FeatureVoteRecord(
      featureId: featureId,
      votes: tally.votes,
      voterIds: List<String>.unmodifiable(tally.voterIds),
      updatedAt: _clock().toUtc(),
    );
    _records[featureId] = next;
    return next;
  }

  @override
  Future<FeatureVotesChecksum> aggregateChecksum() async => checksumFeatureVotes(await listVotes());
}

/// In-memory Feature Votes store used when the catalog itself is in memory.
///
/// Tallies stay on the catalog. Hydration must not treat this empty store as an
/// authoritative zero vote set, and the store never opens Firestore.
class CatalogIsolatedFeatureVotesRepository extends InMemoryFeatureVotesRepository {}
