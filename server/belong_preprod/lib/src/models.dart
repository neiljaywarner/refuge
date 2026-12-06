class const DmMessage({
  required final String id,
  required final String threadId,
  required final String senderId,
  required final String senderName,
  required final List<String> recipientIds,
  required final List<String> recipientNames,
  required final List<String> participantIds,
  required final String subject,
  required final String content,
  required final DateTime sentAt,
});

class const PushDevice({
  required final String memberId,
  required final bool enabled,
  required final String schedule,
  required final String fcmToken,
});

class const FeatureVote({
  required final String featureId,
  required final int votes,
  required final List<String> voterIds,
  final int revision = 0,
});

class const FeedbackNote({
  required final String id,
  required final String? memberId,
  required final String sentiment,
  required final String message,
  required final int? rating,
  required final String forwardStatus,
});

class const SessionAuditRow({
  required final String id,
  required final String endTokenHash,
  required final Map<String, Object> fields,
  required final DateTime? sessionEndedAt,
});

class const BackupRow({
  required final String tableId,
  required final String rowId,
  required final Map<String, Object?> data,
});

class const AccountDeletionRow({
  required final String memberId,
  required final String flavor,
  required final bool softDeleted,
  required final DateTime? deletedAt,
  required final DateTime? restoredAt,
});
