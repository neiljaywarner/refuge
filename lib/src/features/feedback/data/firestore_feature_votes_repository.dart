import 'package:cloud_firestore/cloud_firestore.dart';

import '../domain/feature_votes_repository.dart';
import '../domain/vote_tally.dart';

/// Firestore adapter for `feature_votes`. Default production path.
///
/// Tests inject [seed] so the contract can run without a live project.
/// Live reads and writes use the same collection the current voting
/// repository already persists.
class FirestoreFeatureVotesRepository implements FeatureVotesRepository {
  FirestoreFeatureVotesRepository({
    this.collectionPath = 'feature_votes',
    this.customFirestore,
    List<FeatureVoteRecord>? seed,
    DateTime Function()? clock,
  }) : _memory = seed == null ? null : InMemoryFeatureVotesRepository(seed: seed, clock: clock);

  final String collectionPath;
  final FirebaseFirestore? customFirestore;
  final InMemoryFeatureVotesRepository? _memory;

  FirebaseFirestore? get _firestore {
    if (customFirestore != null) return customFirestore;
    try {
      return FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<FeatureVoteRecord>> listVotes() async {
    final memory = _memory;
    if (memory != null) return memory.listVotes();
    final fs = _requireFirestore();
    final snapshot = await fs.collection(collectionPath).get();
    return [for (final doc in snapshot.docs) _recordFromDoc(doc.id, doc.data())];
  }

  @override
  Future<FeatureVoteRecord?> readVote(String featureId) async {
    final memory = _memory;
    if (memory != null) return memory.readVote(featureId);
    final fs = _requireFirestore();
    final snap = await fs.collection(collectionPath).doc(featureId).get();
    final data = snap.data();
    if (!snap.exists || data == null) return null;
    return _recordFromDoc(snap.id, data);
  }

  @override
  Future<FeatureVoteRecord> vote({
    required String featureId,
    required String voterId,
    required bool wantVoted,
  }) async {
    final memory = _memory;
    if (memory != null) {
      return memory.vote(featureId: featureId, voterId: voterId, wantVoted: wantVoted);
    }
    final fs = _requireFirestore();
    await fs.runTransaction((transaction) async {
      final ref = fs.collection(collectionPath).doc(featureId);
      final snap = await transaction.get(ref);
      final data = snap.data() ?? <String, dynamic>{};
      final votes = (data['votes'] as num?)?.toInt() ?? 0;
      final voterIds =
          (data['voterIds'] as List?)?.map((entry) => entry.toString()).toList() ?? <String>[];
      final tally = applyMemberVote(
        votes: votes,
        voterIds: voterIds,
        uid: voterId,
        wantVoted: wantVoted,
      );
      if (!tally.changed) return;
      final voteFields = <String, dynamic>{
        'votes': tally.votes,
        'voterIds': tally.voterIds,
        'lastVotedAt': FieldValue.serverTimestamp(),
      };
      if (snap.exists) {
        transaction.update(ref, voteFields);
      } else {
        transaction.set(ref, {'id': featureId, ...voteFields});
      }
    });
    final persisted = await readVote(featureId);
    if (persisted == null) {
      // Unvoting a missing document is a no-op, matching in-memory/PowerSync.
      if (!wantVoted) {
        return FeatureVoteRecord(featureId: featureId, votes: 0, voterIds: const []);
      }
      throw StateError('feature_votes/$featureId missing after vote');
    }
    return persisted;
  }

  FirebaseFirestore _requireFirestore() =>
      _firestore ?? (throw StateError('Firestore is unavailable for feature_votes'));

  @override
  Future<FeatureVotesChecksum> aggregateChecksum() async => checksumFeatureVotes(await listVotes());

  FeatureVoteRecord _recordFromDoc(String id, Map<String, dynamic> data) => FeatureVoteRecord(
    featureId: id,
    votes: (data['votes'] as num?)?.toInt() ?? 0,
    voterIds:
        (data['voterIds'] as List?)?.map((entry) => entry.toString()).toList(growable: false) ??
        const <String>[],
    updatedAt: _readUpdatedAt(data),
  );

  DateTime? _readUpdatedAt(Map<String, dynamic> data) {
    final raw = data['lastVotedAt'] ?? data['updatedAt'];
    if (raw is Timestamp) return raw.toDate().toUtc();
    if (raw is DateTime) return raw.toUtc();
    if (raw is String) return DateTime.tryParse(raw)?.toUtc();
    return null;
  }
}
