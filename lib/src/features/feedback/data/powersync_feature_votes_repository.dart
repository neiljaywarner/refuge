import 'dart:convert';

import 'package:powersync/powersync.dart';

import '../../../core/sync/feature_votes_sync_schema.dart';
import '../domain/feature_votes_repository.dart';
import '../domain/vote_tally.dart';

/// PowerSync adapter for `feature_votes`.
///
/// The no-argument constructor stays on the in-memory fallback so existing
/// tests and CI need no network. [PowerSyncFeatureVotesRepository.synced]
/// reads and writes the local PowerSync `feature_votes` table.
class PowerSyncFeatureVotesRepository implements FeatureVotesRepository {
  PowerSyncFeatureVotesRepository({
    List<FeatureVoteRecord> seed = const [],
    DateTime Function()? clock,
  }) : _inner = InMemoryFeatureVotesRepository(seed: seed, clock: clock),
       database = null,
       requireSyncOwner = false,
       hasCompletedFirstSync = null,
       _clock = clock ?? DateTime.now;

  PowerSyncFeatureVotesRepository.synced({
    required this.database,
    this.requireSyncOwner = false,
    DateTime Function()? clock,
    this.hasCompletedFirstSync,
  }) : _inner = null,
       _clock = clock ?? DateTime.now;

  final InMemoryFeatureVotesRepository? _inner;

  /// Injected local store. `null` keeps the in-memory fallback.
  final PowerSyncDatabase? database;

  /// Refuses a vote unless the voter owns the upload queue. A vote taken during
  /// an account change would otherwise be cleared, or sent as the next member.
  final bool requireSyncOwner;
  final DateTime Function() _clock;
  final bool Function()? hasCompletedFirstSync;

  /// True when reads and votes go through the injected PowerSync database.
  bool get usesLocalSyncStore => database != null;

  /// Emits when stored votes change, including votes downloaded by sync.
  Stream<void> get changes =>
      database?.onChange(const ['feature_votes'], triggerImmediately: false) ??
      const Stream.empty();

  @override
  Future<List<FeatureVoteRecord>> listVotes() async {
    final inner = _inner;
    if (inner != null) return inner.listVotes();
    final rows = await _requireDatabase().getAll(
      'SELECT id, votes, voter_ids, updated_at FROM feature_votes',
    );
    return [for (final row in rows) _recordFromRow(row)];
  }

  @override
  Future<FeatureVoteRecord?> readVote(String featureId) async {
    final inner = _inner;
    if (inner != null) return inner.readVote(featureId);
    final row = await _requireDatabase().getOptional(
      'SELECT id, votes, voter_ids, updated_at FROM feature_votes WHERE id = ?',
      [featureId],
    );
    return row == null ? null : _recordFromRow(row);
  }

  @override
  Future<FeatureVoteRecord> vote({
    required String featureId,
    required String voterId,
    required bool wantVoted,
  }) async {
    final inner = _inner;
    if (inner != null) {
      return inner.vote(featureId: featureId, voterId: voterId, wantVoted: wantVoted);
    }
    return _requireDatabase().writeTransaction((tx) async {
      if (requireSyncOwner) {
        bool firstSyncDone;
        if (hasCompletedFirstSync != null) {
          firstSyncDone = hasCompletedFirstSync!();
        } else if (database?.currentStatus.hasSynced != true) {
          firstSyncDone = false;
        } else {
          // Check SQLite directly so a replica cleared via powersync_clear(0)
          // on member switch cannot pass a stale in-memory currentStatus.hasSynced.
          final statusRow = await tx.getOptional(
            'SELECT powersync_offline_sync_status() AS status',
          );
          final rawStatus = statusRow?['status'];
          final decoded = rawStatus is String && rawStatus.isNotEmpty
              ? jsonDecode(rawStatus)
              : null;
          // PowerSync reports sync completion per priority. Like the SDK, treat
          // the replica as downloaded only when its full-sync entry has synced.
          final priorities = decoded is Map ? decoded['priority_status'] : null;
          firstSyncDone = false;
          if (priorities is List) {
            for (final entry in priorities) {
              if (entry is Map &&
                  entry['priority'] == StreamPriority.fullSyncPriority.priorityNumber) {
                firstSyncDone = entry['has_synced'] == true && entry['last_synced_at'] is int;
                break;
              }
            }
          }
        }
        if (!firstSyncDone) {
          throw StateError('The vote was not saved because votes have not finished downloading');
        }
        final owner = await tx.getOptional('SELECT uid FROM ${syncOwnerTable.name}');
        if (owner?['uid'] != voterId) {
          throw StateError('The vote was not saved because the account is still changing');
        }
      }
      final row = await tx.getOptional(
        'SELECT id, votes, voter_ids, updated_at FROM feature_votes WHERE id = ?',
        [featureId],
      );
      final existing = row == null ? null : _recordFromRow(row);
      if (existing == null && !wantVoted) {
        return FeatureVoteRecord(featureId: featureId, votes: 0, voterIds: const []);
      }
      final current =
          existing ?? FeatureVoteRecord(featureId: featureId, votes: 0, voterIds: const []);
      final tally = applyMemberVote(
        votes: current.votes,
        voterIds: current.voterIds,
        uid: voterId,
        wantVoted: wantVoted,
      );
      if (!tally.changed) return current;
      final updatedAt = _clock().toUtc();
      await tx.execute(
        'INSERT OR REPLACE INTO feature_votes (id, votes, voter_ids, updated_at) VALUES (?, ?, ?, ?)',
        [featureId, tally.votes, jsonEncode(tally.voterIds), updatedAt.toIso8601String()],
      );
      return FeatureVoteRecord(
        featureId: featureId,
        votes: tally.votes,
        voterIds: List<String>.unmodifiable(tally.voterIds),
        updatedAt: updatedAt,
      );
    });
  }

  @override
  Future<FeatureVotesChecksum> aggregateChecksum() async => checksumFeatureVotes(await listVotes());

  PowerSyncDatabase _requireDatabase() =>
      database ?? (throw StateError('PowerSync database is unavailable for feature_votes'));

  FeatureVoteRecord _recordFromRow(Map<String, Object?> row) => FeatureVoteRecord(
    featureId: row['id']! as String,
    votes: (row['votes'] as num?)?.toInt() ?? 0,
    voterIds: _readVoterIds(row['voter_ids']),
    updatedAt: _readUpdatedAt(row['updated_at']),
  );

  List<String> _readVoterIds(Object? raw) {
    if (raw is List) {
      return [for (final entry in raw) entry.toString()];
    }
    if (raw is! String || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return [for (final entry in decoded) entry.toString()];
  }

  DateTime? _readUpdatedAt(Object? raw) {
    if (raw is DateTime) return raw.toUtc();
    if (raw is String) return DateTime.tryParse(raw)?.toUtc();
    return null;
  }
}
