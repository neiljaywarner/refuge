import 'package:postgres/postgres.dart' as pg;

import 'codec.dart';
import 'models.dart';
import 'store.dart';

/// Postgres store for the `belong_preprod` database. SQL uses named parameters.
class PostgresBelongStore implements BelongStore {
  PostgresBelongStore(this.pool);

  final pg.Pool<void> pool;

  @override
  Future<void> upsertMessage(DmMessage message) async {
    final result = await pool.execute(
      pg.Sql.named('''
        INSERT INTO dm_messages (
          id, thread_id, sender_id, sender_name, recipient_ids, recipient_names,
          participant_ids, subject, content, sent_at
        ) VALUES (
          @id, @thread_id, @sender_id, @sender_name, @recipient_ids, @recipient_names,
          @participant_ids, @subject, @content, @sent_at
        )
        ON CONFLICT (id) DO UPDATE SET
          thread_id = EXCLUDED.thread_id,
          sender_name = EXCLUDED.sender_name,
          recipient_ids = EXCLUDED.recipient_ids,
          recipient_names = EXCLUDED.recipient_names,
          participant_ids = EXCLUDED.participant_ids,
          subject = EXCLUDED.subject,
          content = EXCLUDED.content,
          sent_at = EXCLUDED.sent_at
        WHERE dm_messages.sender_id = EXCLUDED.sender_id
        RETURNING id
      '''),
      parameters: {
        'id': message.id,
        'thread_id': message.threadId,
        'sender_id': message.senderId,
        'sender_name': message.senderName,
        'recipient_ids': encodeStringList(message.recipientIds),
        'recipient_names': encodeStringList(message.recipientNames),
        'participant_ids': encodeStringList(message.participantIds),
        'subject': message.subject,
        'content': message.content,
        'sent_at': message.sentAt.toUtc(),
      },
    );
    if (result.isEmpty) throw const StoreConflict('not the sender');
  }

  @override
  Future<DmMessage?> readMessage(String id) async {
    final result = await pool.execute(
      pg.Sql.named('SELECT * FROM dm_messages WHERE id = @id'),
      parameters: {'id': id},
    );
    if (result.isEmpty) return null;
    return _message(result.first.toColumnMap());
  }

  @override
  Future<List<DmMessage>> messagesForParticipant(String participantId) async {
    final result = await pool.execute(
      pg.Sql.named('''
        SELECT * FROM dm_messages
        WHERE participant_ids::jsonb @> @needle::jsonb
        ORDER BY sent_at DESC
      '''),
      parameters: {
        'needle': encodeStringList([participantId]),
      },
    );
    return [for (final row in result) _message(row.toColumnMap())];
  }

  @override
  Future<void> upsertDevice(PushDevice device) async {
    await pool.execute(
      pg.Sql.named('''
        INSERT INTO push_devices (member_id, enabled, schedule, fcm_token, updated_at)
        VALUES (@member_id, @enabled, @schedule, @fcm_token, NOW())
        ON CONFLICT (member_id) DO UPDATE SET
          enabled = EXCLUDED.enabled,
          schedule = EXCLUDED.schedule,
          fcm_token = EXCLUDED.fcm_token,
          updated_at = NOW()
      '''),
      parameters: {
        'member_id': device.memberId,
        'enabled': device.enabled,
        'schedule': device.schedule,
        'fcm_token': device.fcmToken,
      },
    );
  }

  @override
  Future<PushDevice?> readDevice(String memberId) async {
    final result = await pool.execute(
      pg.Sql.named('SELECT * FROM push_devices WHERE member_id = @member_id'),
      parameters: {'member_id': memberId},
    );
    if (result.isEmpty) return null;
    final row = result.first.toColumnMap();
    return PushDevice(
      memberId: row['member_id'].toString(),
      enabled: row['enabled'] == true,
      schedule: row['schedule'].toString(),
      fcmToken: row['fcm_token'].toString(),
    );
  }

  @override
  Future<void> insertOutbox({
    required String id,
    required String messageId,
    required String recipientId,
    required String body,
    required bool quiet,
    required String status,
  }) async {
    await pool.execute(
      pg.Sql.named('''
        INSERT INTO push_outbox (id, message_id, recipient_id, body, quiet, status)
        VALUES (@id, @message_id, @recipient_id, @body, @quiet, @status)
      '''),
      parameters: {
        'id': id,
        'message_id': messageId,
        'recipient_id': recipientId,
        'body': body,
        'quiet': quiet,
        'status': status,
      },
    );
  }

  @override
  Future<FeatureVote?> readVote(String featureId) async {
    final result = await pool.execute(
      pg.Sql.named('SELECT * FROM feature_votes WHERE feature_id = @feature_id'),
      parameters: {'feature_id': featureId},
    );
    if (result.isEmpty) return null;
    return _vote(result.first.toColumnMap());
  }

  @override
  Future<void> upsertVote(FeatureVote vote) async {
    await pool.execute(
      pg.Sql.named('''
        INSERT INTO feature_votes (feature_id, votes, voter_ids, revision, updated_at)
        VALUES (@feature_id, @votes, @voter_ids, @revision, NOW())
        ON CONFLICT (feature_id) DO UPDATE SET
          votes = EXCLUDED.votes,
          voter_ids = EXCLUDED.voter_ids,
          revision = EXCLUDED.revision,
          updated_at = NOW()
      '''),
      parameters: {
        'feature_id': vote.featureId,
        'votes': vote.votes,
        'voter_ids': encodeStringList(vote.voterIds),
        'revision': vote.revision,
      },
    );
  }

  @override
  Future<FeatureVote> applyVote({
    required String featureId,
    String? memberId,
    required bool userVoted,
    int? absoluteVotes,
    required int revision,
  }) {
    return pool.runTx((session) async {
      await session.execute(
        pg.Sql.named('SELECT pg_advisory_xact_lock(hashtext(@feature_id))'),
        parameters: {'feature_id': featureId},
      );
      final existingResult = await session.execute(
        pg.Sql.named('SELECT * FROM feature_votes WHERE feature_id = @feature_id FOR UPDATE'),
        parameters: {'feature_id': featureId},
      );
      FeatureVote? existing;
      var memberRevisions = const <String, int>{};
      if (existingResult.isNotEmpty) {
        final row = existingResult.first.toColumnMap();
        existing = _vote(row);
        memberRevisions = decodeRevisionMap('${row['member_revisions'] ?? '{}'}');
      }
      final planned = planVote(
        featureId: featureId,
        existing: existing,
        memberRevisions: memberRevisions,
        memberId: memberId,
        userVoted: userVoted,
        absoluteVotes: absoluteVotes,
        revision: revision,
      );
      if (!planned.applied) return planned.vote;
      final vote = planned.vote;
      await session.execute(
        pg.Sql.named('''
          INSERT INTO feature_votes (
            feature_id, votes, voter_ids, revision, member_revisions, updated_at
          ) VALUES (
            @feature_id, @votes, @voter_ids, @revision, @member_revisions, NOW()
          )
          ON CONFLICT (feature_id) DO UPDATE SET
            votes = EXCLUDED.votes,
            voter_ids = EXCLUDED.voter_ids,
            revision = EXCLUDED.revision,
            member_revisions = EXCLUDED.member_revisions,
            updated_at = NOW()
        '''),
        parameters: {
          'feature_id': vote.featureId,
          'votes': vote.votes,
          'voter_ids': encodeStringList(vote.voterIds),
          'revision': vote.revision,
          'member_revisions': encodeRevisionMap(planned.memberRevisions),
        },
      );
      return vote;
    });
  }

  @override
  Future<List<FeatureVote>> listVotes() async {
    final result = await pool.execute('SELECT * FROM feature_votes ORDER BY feature_id ASC');
    return [for (final row in result) _vote(row.toColumnMap())];
  }

  @override
  Future<void> insertFeedback(FeedbackNote note) async {
    final result = await pool.execute(
      pg.Sql.named('''
        INSERT INTO member_feedback (
          id, member_id, sentiment, message, rating, forward_status
        ) VALUES (
          @id, @member_id, @sentiment, @message, @rating, @forward_status
        )
        ON CONFLICT (id) DO UPDATE SET
          sentiment = EXCLUDED.sentiment,
          message = EXCLUDED.message,
          rating = EXCLUDED.rating,
          forward_status = EXCLUDED.forward_status
        WHERE member_feedback.member_id IS NOT DISTINCT FROM EXCLUDED.member_id
        RETURNING id
      '''),
      parameters: {
        'id': note.id,
        'member_id': note.memberId,
        'sentiment': note.sentiment,
        'message': note.message,
        'rating': note.rating,
        'forward_status': note.forwardStatus,
      },
    );
    if (result.isEmpty) throw const StoreConflict('not the author');
  }

  @override
  Future<void> createSession(SessionAuditRow row) async {
    final fields = row.fields;
    await pool.execute(
      pg.Sql.named('''
        INSERT INTO client_session_audits (
          id, end_token_hash, city, timezone, locale, os_name, os_version,
          app_version, app_build, platform, session_started_at, session_ended_at
        ) VALUES (
          @id, @end_token_hash, @city, @timezone, @locale, @os_name, @os_version,
          @app_version, @app_build, @platform, @session_started_at, @session_ended_at
        )
      '''),
      parameters: {
        'id': row.id,
        'end_token_hash': row.endTokenHash,
        'city': fields['city'],
        'timezone': fields['timezone'],
        'locale': fields['locale'],
        'os_name': fields['osName'],
        'os_version': fields['osVersion'],
        'app_version': fields['appVersion'],
        'app_build': fields['appBuild'],
        'platform': fields['platform'],
        'session_started_at': DateTime.parse(fields['sessionStartedAt'].toString()).toUtc(),
        'session_ended_at': row.sessionEndedAt?.toUtc(),
      },
    );
  }

  @override
  Future<SessionAuditRow?> readSession(String id) async {
    final result = await pool.execute(
      pg.Sql.named('SELECT * FROM client_session_audits WHERE id = @id'),
      parameters: {'id': id},
    );
    if (result.isEmpty) return null;
    return _session(result.first.toColumnMap());
  }

  @override
  Future<void> markSessionEnded({required String id, required DateTime sessionEndedAt}) async {
    await pool.execute(
      pg.Sql.named('''
        UPDATE client_session_audits
        SET session_ended_at = @session_ended_at
        WHERE id = @id
      '''),
      parameters: {'id': id, 'session_ended_at': sessionEndedAt.toUtc()},
    );
  }

  @override
  Future<void> upsertBackup(BackupRow row) async {
    final data = row.data;
    await pool.execute(
      pg.Sql.named('''
        INSERT INTO backup_rows (
          table_id, row_id, source_path, source_id, source_updated_at, mirrored_at, payload
        ) VALUES (
          @table_id, @row_id, @source_path, @source_id, @source_updated_at, @mirrored_at, @payload
        )
        ON CONFLICT (table_id, row_id) DO UPDATE SET
          source_path = EXCLUDED.source_path,
          source_id = EXCLUDED.source_id,
          source_updated_at = EXCLUDED.source_updated_at,
          mirrored_at = EXCLUDED.mirrored_at,
          payload = EXCLUDED.payload
      '''),
      parameters: {
        'table_id': row.tableId,
        'row_id': row.rowId,
        'source_path': data['sourcePath'],
        'source_id': data['sourceId'],
        'source_updated_at': data['sourceUpdatedAt'],
        'mirrored_at': data['mirroredAt'],
        'payload': encodeJsonMap(data),
      },
    );
  }

  @override
  Future<List<BackupRow>> listBackup(String tableId) async {
    final result = await pool.execute(
      pg.Sql.named('''
        SELECT * FROM backup_rows WHERE table_id = @table_id ORDER BY row_id ASC
      '''),
      parameters: {'table_id': tableId},
    );
    return [
      for (final row in result)
        BackupRow(
          tableId: row.toColumnMap()['table_id'].toString(),
          rowId: row.toColumnMap()['row_id'].toString(),
          data: decodeJsonMap(row.toColumnMap()['payload'].toString()),
        ),
    ];
  }

  @override
  Future<void> upsertDeletion(AccountDeletionRow row) async {
    await pool.execute(
      pg.Sql.named('''
        INSERT INTO account_deletions (
          member_id, flavor, soft_deleted, deleted_at, restored_at, updated_at
        ) VALUES (
          @member_id, @flavor, @soft_deleted, @deleted_at, @restored_at, NOW()
        )
        ON CONFLICT (member_id, flavor) DO UPDATE SET
          soft_deleted = EXCLUDED.soft_deleted,
          deleted_at = COALESCE(EXCLUDED.deleted_at, account_deletions.deleted_at),
          restored_at = EXCLUDED.restored_at,
          updated_at = NOW()
      '''),
      parameters: {
        'member_id': row.memberId,
        'flavor': row.flavor,
        'soft_deleted': row.softDeleted,
        'deleted_at': row.deletedAt?.toUtc(),
        'restored_at': row.restoredAt?.toUtc(),
      },
    );
  }

  @override
  Future<AccountDeletionRow?> readDeletion({
    required String memberId,
    required String flavor,
  }) async {
    final result = await pool.execute(
      pg.Sql.named('''
        SELECT * FROM account_deletions
        WHERE member_id = @member_id AND flavor = @flavor
      '''),
      parameters: {'member_id': memberId, 'flavor': flavor},
    );
    if (result.isEmpty) return null;
    final row = result.first.toColumnMap();
    return AccountDeletionRow(
      memberId: row['member_id'].toString(),
      flavor: row['flavor'].toString(),
      softDeleted: row['soft_deleted'] == true,
      deletedAt: row['deleted_at'] as DateTime?,
      restoredAt: row['restored_at'] as DateTime?,
    );
  }
}

DmMessage _message(Map<String, Object?> row) {
  return DmMessage(
    id: row['id'].toString(),
    threadId: row['thread_id'].toString(),
    senderId: row['sender_id'].toString(),
    senderName: row['sender_name'].toString(),
    recipientIds: decodeStringList(row['recipient_ids'].toString()),
    recipientNames: decodeStringList(row['recipient_names'].toString()),
    participantIds: decodeStringList(row['participant_ids'].toString()),
    subject: row['subject'].toString(),
    content: row['content'].toString(),
    sentAt: (row['sent_at'] as DateTime).toUtc(),
  );
}

FeatureVote _vote(Map<String, Object?> row) {
  final revision = row['revision'];
  return FeatureVote(
    featureId: row['feature_id'].toString(),
    votes: (row['votes'] as num).toInt(),
    voterIds: decodeStringList(row['voter_ids'].toString()),
    revision: revision is num ? revision.toInt() : 0,
  );
}

SessionAuditRow _session(Map<String, Object?> row) {
  final fields = <String, Object>{
    'timezone': row['timezone'].toString(),
    'osName': row['os_name'].toString(),
    'appVersion': row['app_version'].toString(),
    'platform': row['platform'].toString(),
    'sessionStartedAt': (row['session_started_at'] as DateTime).toUtc().toIso8601String(),
  };
  void add(String key, String column) {
    final value = row[column];
    if (value != null && value.toString().isNotEmpty) fields[key] = value.toString();
  }

  add('city', 'city');
  add('locale', 'locale');
  add('osVersion', 'os_version');
  add('appBuild', 'app_build');
  final ended = row['session_ended_at'];
  return SessionAuditRow(
    id: row['id'].toString(),
    endTokenHash: row['end_token_hash'].toString(),
    fields: fields,
    sessionEndedAt: ended is DateTime ? ended.toUtc() : null,
  );
}
