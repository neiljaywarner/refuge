import 'models.dart';

/// Persistence for the Belong preprod tenant. Tests use memory. The process
/// uses Postgres.
abstract interface class BelongStore {
  Future<void> upsertMessage(DmMessage message);

  Future<DmMessage?> readMessage(String id);

  Future<List<DmMessage>> messagesForParticipant(String participantId);

  Future<void> upsertDevice(PushDevice device);

  Future<PushDevice?> readDevice(String memberId);

  Future<void> insertOutbox({
    required String id,
    required String messageId,
    required String recipientId,
    required String body,
    required bool quiet,
    required String status,
  });

  Future<FeatureVote?> readVote(String featureId);

  Future<void> upsertVote(FeatureVote vote);

  /// One member change, serialized per feature so two votes cannot drop each other.
  ///
  /// [revision] is ordered per member. One member's revision does not drop
  /// another member's vote. A stale revision from the same member is ignored.
  Future<FeatureVote> applyVote({
    required String featureId,
    String? memberId,
    required bool userVoted,
    int? absoluteVotes,
    required int revision,
  });

  Future<List<FeatureVote>> listVotes();

  Future<void> insertFeedback(FeedbackNote note);

  Future<void> createSession(SessionAuditRow row);

  Future<SessionAuditRow?> readSession(String id);

  Future<void> markSessionEnded({required String id, required DateTime sessionEndedAt});

  Future<void> upsertBackup(BackupRow row);

  Future<List<BackupRow>> listBackup(String tableId);

  Future<void> upsertDeletion(AccountDeletionRow row);

  Future<AccountDeletionRow?> readDeletion({required String memberId, required String flavor});
}

/// A write would replace another member's row.
class StoreConflict implements Exception {
  const StoreConflict(this.message);

  final String message;

  @override
  String toString() => message;
}

class const PlannedVote({
  required final FeatureVote vote,
  required final bool applied,
  required final Map<String, int> memberRevisions,
});

/// Plans one vote. Member revisions replay only that member's own change.
PlannedVote planVote({
  required String featureId,
  required FeatureVote? existing,
  required Map<String, int> memberRevisions,
  required String? memberId,
  required bool userVoted,
  required int? absoluteVotes,
  required int revision,
}) {
  if (memberId != null) {
    final prior = memberRevisions[memberId];
    if (revision > 0 && prior != null && revision <= prior) {
      return PlannedVote(
        vote:
            existing ??
            FeatureVote(featureId: featureId, votes: 0, voterIds: const [], revision: prior),
        applied: false,
        memberRevisions: memberRevisions,
      );
    }
  } else if (existing != null && revision > 0 && revision <= existing.revision) {
    return PlannedVote(vote: existing, applied: false, memberRevisions: memberRevisions);
  }

  final voters = {...?existing?.voterIds};
  if (memberId != null) {
    if (userVoted) {
      voters.add(memberId);
    } else {
      voters.remove(memberId);
    }
  }
  final count = memberId != null ? voters.length : (absoluteVotes ?? existing?.votes ?? 0);
  final current = existing?.revision ?? 0;
  final nextRevision = revision > current ? revision : current;
  final revisions = Map<String, int>.of(memberRevisions);
  if (memberId != null && revision > 0) revisions[memberId] = revision;
  return PlannedVote(
    vote: FeatureVote(
      featureId: featureId,
      votes: count < 0 ? 0 : count,
      voterIds: voters.toList()..sort(),
      revision: nextRevision,
    ),
    applied: true,
    memberRevisions: revisions,
  );
}
