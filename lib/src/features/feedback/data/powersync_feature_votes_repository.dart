import '../domain/feature_votes_repository.dart';

/// PowerSync-ready placeholder for `feature_votes`.
///
/// Holds the same contract as [FirestoreFeatureVotesRepository] in memory.
/// No sync client and no vendor package are imported in this slice.
class PowerSyncFeatureVotesRepository implements FeatureVotesRepository {
  PowerSyncFeatureVotesRepository({
    List<FeatureVoteRecord> seed = const [],
    DateTime Function()? clock,
  }) : _inner = InMemoryFeatureVotesRepository(seed: seed, clock: clock);

  final InMemoryFeatureVotesRepository _inner;

  @override
  Future<List<FeatureVoteRecord>> listVotes() => _inner.listVotes();

  @override
  Future<FeatureVoteRecord?> readVote(String featureId) => _inner.readVote(featureId);

  @override
  Future<FeatureVoteRecord> vote({
    required String featureId,
    required String voterId,
    required bool wantVoted,
  }) => _inner.vote(featureId: featureId, voterId: voterId, wantVoted: wantVoted);

  @override
  Future<FeatureVotesChecksum> aggregateChecksum() => _inner.aggregateChecksum();
}
