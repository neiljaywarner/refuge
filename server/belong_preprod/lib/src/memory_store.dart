import 'dart:async';

import 'models.dart';
import 'store.dart';

/// In-process store for endpoint tests. Not used on the VPS.
class MemoryBelongStore implements BelongStore {
  final Map<String, DmMessage> messages = {};
  final Map<String, PushDevice> devices = {};
  final List<Map<String, Object?>> outbox = [];
  final Map<String, FeatureVote> votes = {};
  final Map<String, Map<String, int>> _memberRevisions = {};
  final Map<String, Future<void>> _voteLocks = {};
  final Map<String, FeedbackNote> feedback = {};
  final Map<String, SessionAuditRow> sessions = {};
  final Map<String, BackupRow> backups = {};
  final Map<String, AccountDeletionRow> deletions = {};

  @override
  Future<void> upsertMessage(DmMessage message) async {
    final existing = messages[message.id];
    if (existing != null && existing.senderId != message.senderId) {
      throw const StoreConflict('not the sender');
    }
    messages[message.id] = message;
  }

  @override
  Future<DmMessage?> readMessage(String id) async => messages[id];

  @override
  Future<List<DmMessage>> messagesForParticipant(String participantId) async {
    final rows = messages.values.where((message) => message.participantIds.contains(participantId));
    final list = rows.toList()..sort((a, b) => b.sentAt.compareTo(a.sentAt));
    return list;
  }

  @override
  Future<void> upsertDevice(PushDevice device) async {
    devices[device.memberId] = device;
  }

  @override
  Future<PushDevice?> readDevice(String memberId) async => devices[memberId];

  @override
  Future<void> insertOutbox({
    required String id,
    required String messageId,
    required String recipientId,
    required String body,
    required bool quiet,
    required String status,
  }) async {
    outbox.add({
      'id': id,
      'messageId': messageId,
      'recipientId': recipientId,
      'body': body,
      'quiet': quiet,
      'status': status,
    });
  }

  @override
  Future<FeatureVote?> readVote(String featureId) async => votes[featureId];

  @override
  Future<void> upsertVote(FeatureVote vote) async {
    votes[vote.featureId] = vote;
  }

  @override
  Future<FeatureVote> applyVote({
    required String featureId,
    String? memberId,
    required bool userVoted,
    int? absoluteVotes,
    required int revision,
  }) {
    final previous = _voteLocks[featureId] ?? Future<void>.value();
    final gate = Completer<void>();
    _voteLocks[featureId] = gate.future;
    return previous.then((_) async {
      try {
        final planned = planVote(
          featureId: featureId,
          existing: votes[featureId],
          memberRevisions: _memberRevisions[featureId] ?? const {},
          memberId: memberId,
          userVoted: userVoted,
          absoluteVotes: absoluteVotes,
          revision: revision,
        );
        if (!planned.applied) return planned.vote;
        votes[featureId] = planned.vote;
        _memberRevisions[featureId] = planned.memberRevisions;
        return planned.vote;
      } finally {
        gate.complete();
      }
    });
  }

  @override
  Future<List<FeatureVote>> listVotes() async {
    final list = votes.values.toList()..sort((a, b) => a.featureId.compareTo(b.featureId));
    return list;
  }

  @override
  Future<void> insertFeedback(FeedbackNote note) async {
    final existing = feedback[note.id];
    if (existing != null && existing.memberId != note.memberId) {
      throw const StoreConflict('not the author');
    }
    feedback[note.id] = note;
  }

  @override
  Future<void> createSession(SessionAuditRow row) async {
    sessions[row.id] = row;
  }

  @override
  Future<SessionAuditRow?> readSession(String id) async => sessions[id];

  @override
  Future<void> markSessionEnded({required String id, required DateTime sessionEndedAt}) async {
    final current = sessions[id];
    if (current == null) return;
    sessions[id] = SessionAuditRow(
      id: current.id,
      endTokenHash: current.endTokenHash,
      fields: current.fields,
      sessionEndedAt: sessionEndedAt.toUtc(),
    );
  }

  @override
  Future<void> upsertBackup(BackupRow row) async {
    backups['${row.tableId}/${row.rowId}'] = row;
  }

  @override
  Future<List<BackupRow>> listBackup(String tableId) async {
    final list = backups.values.where((row) => row.tableId == tableId).toList()
      ..sort((a, b) => a.rowId.compareTo(b.rowId));
    return list;
  }

  @override
  Future<void> upsertDeletion(AccountDeletionRow row) async {
    deletions['${row.flavor}/${row.memberId}'] = row;
  }

  @override
  Future<AccountDeletionRow?> readDeletion({
    required String memberId,
    required String flavor,
  }) async => deletions['$flavor/$memberId'];
}
