import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../domain/feature_votes_repository.dart';
import '../domain/feedback_and_voting_models.dart';
import '../domain/vote_tally.dart';
import '../../auth/domain/preprod_demo_account.dart';

/// Firestore adapter for `feature_votes`. Default production path.
///
/// Tests inject [seed] so the contract can run without a live project.
/// Live reads and writes use the same collection the current voting
/// repository already persists.
class FirestoreFeatureVotesRepository implements FeatureVotesRepository {
  FirestoreFeatureVotesRepository({
    this.collectionPath = 'feature_votes',
    this.customFirestore,
    this.readbackTimeout = const Duration(seconds: 2),
    List<FeatureVoteRecord>? seed,
    DateTime Function()? clock,
  }) : _memory = seed == null ? null : InMemoryFeatureVotesRepository(seed: seed, clock: clock);

  final String collectionPath;
  final FirebaseFirestore? customFirestore;
  final Duration readbackTimeout;
  final InMemoryFeatureVotesRepository? _memory;

  FirebaseFirestore? get _firestore {
    if (preProdDemoSkipsFirestore) return null;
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
    if (preProdDemoSkipsFirestore) return const [];
    final fs = _requireFirestore();
    final snapshot = await fs.collection(collectionPath).get();
    return [for (final doc in snapshot.docs) _recordFromDoc(doc.id, doc.data())];
  }

  @override
  Future<FeatureVoteRecord?> readVote(String featureId) async {
    final memory = _memory;
    if (memory != null) return memory.readVote(featureId);
    if (preProdDemoSkipsFirestore) return null;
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
    if (preProdDemoSkipsFirestore) {
      return FeatureVoteRecord(featureId: featureId, votes: 0, voterIds: const []);
    }
    final fs = _requireFirestore();
    VoteTallyResult? committedTally;
    var documentExisted = false;
    await fs.runTransaction((transaction) async {
      final ref = fs.collection(collectionPath).doc(featureId);
      final snap = await transaction.get(ref);
      documentExisted = snap.exists;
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
      committedTally = tally;
      if (!tally.changed) return;
      final voteFields = <String, dynamic>{
        'votes': tally.votes,
        'voterIds': tally.voterIds,
        'lastVotedAt': FieldValue.serverTimestamp(),
      };
      if (snap.exists) {
        transaction.update(ref, voteFields);
      } else {
        transaction.set(ref, {'id': featureId, ..._catalogFields(featureId), ...voteFields});
      }
    });
    // Prefer the persisted record so callers see lastVotedAt. A failed readback
    // still returns the committed tally so the write is not reported as lost.
    try {
      final persisted = await readVote(featureId).timeout(readbackTimeout);
      if (persisted != null) return persisted;
    } catch (_) {
      // A confirmed commit must not surface as a failed vote if readback fails.
    }
    if (!wantVoted && !documentExisted) {
      return FeatureVoteRecord(featureId: featureId, votes: 0, voterIds: const []);
    }
    final tally = committedTally;
    if (tally == null) {
      throw StateError('feature_votes/$featureId missing after vote');
    }
    return FeatureVoteRecord(
      featureId: featureId,
      votes: tally.votes,
      voterIds: List<String>.unmodifiable(tally.voterIds),
    );
  }

  Map<String, dynamic> _catalogFields(String featureId) {
    for (final item in kDefaultBelongVotableFeatures) {
      if (item.id == featureId) {
        return {'title': item.title, 'description': item.description, 'stage': item.stage.name};
      }
    }
    return const {};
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
