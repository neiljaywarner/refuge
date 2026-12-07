import 'dart:async';

import 'models.dart';
import 'store.dart';

/// Shared maps so two tenant stores can prove they do not see each other.
class MemoryPartitions {
  final messages = <String, DmMessage>{};
  final devices = <String, PushDevice>{};
  final outbox = <Map<String, Object?>>[];
  final votes = <String, FeatureVote>{};
  final voteLocks = <String, Future<void>>{};
  final feedback = <String, FeedbackNote>{};
  final sessions = <String, SessionAuditRow>{};
  final backups = <String, BackupRow>{};
  final deletions = <String, AccountDeletionRow>{};
}

/// In-process store for endpoint tests. Not used on the VPS.
///
/// Keys include [tenantId]. The default is Belong, which matches callers that
/// construct `MemoryBelongStore()` with no arguments.
class MemoryBelongStore implements BelongStore {
  MemoryBelongStore({this.tenantId = 'belong', MemoryPartitions? partitions})
    : _partitions = partitions ?? MemoryPartitions();

  final String tenantId;
  final MemoryPartitions _partitions;

  String _key(String id) => '$tenantId\x00$id';

  List<Map<String, Object?>> get outbox => [
    for (final row in _partitions.outbox)
      if (row['tenantId'] == tenantId) row,
  ];

  Map<String, AccountDeletionRow> get deletions => {
    for (final entry in _partitions.deletions.entries)
      if (entry.key.startsWith('$tenantId\x00')) entry.key: entry.value,
  };

  @override
  Future<void> upsertMessage(DmMessage message) async {
    _partitions.messages[_key(message.id)] = message;
  }

  @override
  Future<DmMessage?> readMessage(String id) async => _partitions.messages[_key(id)];

  @override
  Future<List<DmMessage>> messagesForParticipant(String participantId) async {
    final prefix = '$tenantId\x00';
    final rows = _partitions.messages.entries
        .where((entry) => entry.key.startsWith(prefix))
        .map((entry) => entry.value)
        .where((message) => message.participantIds.contains(participantId));
    final list = rows.toList()..sort((a, b) => b.sentAt.compareTo(a.sentAt));
    return list;
  }

  @override
  Future<void> upsertDevice(PushDevice device) async {
    _partitions.devices[_key(device.memberId)] = device;
  }

  @override
  Future<PushDevice?> readDevice(String memberId) async => _partitions.devices[_key(memberId)];

  @override
  Future<void> insertOutbox({
    required String id,
    required String messageId,
    required String recipientId,
    required String body,
    required bool quiet,
    required String status,
  }) async {
    _partitions.outbox.add({
      'tenantId': tenantId,
      'id': id,
      'messageId': messageId,
      'recipientId': recipientId,
      'body': body,
      'quiet': quiet,
      'status': status,
    });
  }

  @override
  Future<FeatureVote?> readVote(String featureId) async => _partitions.votes[_key(featureId)];

  @override
  Future<void> upsertVote(FeatureVote vote) async {
    _partitions.votes[_key(vote.featureId)] = vote;
  }

  @override
  Future<FeatureVote> applyVote({
    required String featureId,
    String? memberId,
    required bool userVoted,
    int? absoluteVotes,
    required int revision,
  }) {
    final key = _key(featureId);
    final previous = _partitions.voteLocks[key] ?? Future<void>.value();
    final gate = Completer<void>();
    _partitions.voteLocks[key] = gate.future;
    return previous.then((_) async {
      try {
        final existing = _partitions.votes[key];
        if (existing != null && revision > 0 && revision <= existing.revision) {
          return existing;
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
        final vote = FeatureVote(
          featureId: featureId,
          votes: count < 0 ? 0 : count,
          voterIds: voters.toList()..sort(),
          revision: revision > 0 ? revision : existing?.revision ?? 0,
        );
        _partitions.votes[key] = vote;
        return vote;
      } finally {
        gate.complete();
      }
    });
  }

  @override
  Future<List<FeatureVote>> listVotes() async {
    final prefix = '$tenantId\x00';
    final list =
        _partitions.votes.entries
            .where((entry) => entry.key.startsWith(prefix))
            .map((entry) => entry.value)
            .toList()
          ..sort((a, b) => a.featureId.compareTo(b.featureId));
    return list;
  }

  @override
  Future<void> insertFeedback(FeedbackNote note) async {
    _partitions.feedback[_key(note.id)] = note;
  }

  @override
  Future<void> createSession(SessionAuditRow row) async {
    _partitions.sessions[_key(row.id)] = row;
  }

  @override
  Future<SessionAuditRow?> readSession(String id) async => _partitions.sessions[_key(id)];

  @override
  Future<void> markSessionEnded({required String id, required DateTime sessionEndedAt}) async {
    final current = _partitions.sessions[_key(id)];
    if (current == null) return;
    _partitions.sessions[_key(id)] = SessionAuditRow(
      id: current.id,
      endTokenHash: current.endTokenHash,
      fields: current.fields,
      sessionEndedAt: sessionEndedAt.toUtc(),
    );
  }

  @override
  Future<void> upsertBackup(BackupRow row) async {
    _partitions.backups[_key('${row.tableId}/${row.rowId}')] = row;
  }

  @override
  Future<List<BackupRow>> listBackup(String tableId) async {
    final prefix = '$tenantId\x00';
    final list =
        _partitions.backups.entries
            .where((entry) => entry.key.startsWith(prefix))
            .map((entry) => entry.value)
            .where((row) => row.tableId == tableId)
            .toList()
          ..sort((a, b) => a.rowId.compareTo(b.rowId));
    return list;
  }

  @override
  Future<void> upsertDeletion(AccountDeletionRow row) async {
    _partitions.deletions[_key('${row.flavor}/${row.memberId}')] = row;
  }

  @override
  Future<AccountDeletionRow?> readDeletion({
    required String memberId,
    required String flavor,
  }) async => _partitions.deletions[_key('$flavor/$memberId')];
}
