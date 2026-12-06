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
