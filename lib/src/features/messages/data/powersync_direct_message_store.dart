import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth;
import 'package:powersync/powersync.dart';

import '../../../core/logging/app_logger.dart';
import '../../auth/domain/preprod_demo_account.dart';
import '../../reflections/data/powersync_queue_owner.dart';
import '../domain/message_thread.dart';

PowerSyncDatabase? _database;

/// Binds the startup PowerSync database used to keep sample-thread replies.
void bindDirectMessagesDatabase(PowerSyncDatabase database) => _database = database;

/// Clears the binding between tests.
void resetDirectMessagesDatabase() => _database = null;

/// The PowerSync subject that owns this session's direct messages, or null.
///
/// A pre-prod demo session has no Firebase account and syncs as
/// [kPreProdDemoUserId], which is also the `sender_id` the gateway requires.
String? directMessageSenderId() {
  if (preProdDemoSessionStore.isActive) return kPreProdDemoUserId;
  try {
    final uid = FirebaseAuth.instance.currentUser?.uid.trim();
    return uid == null || uid.isEmpty ? null : uid;
  } catch (_) {
    return null;
  }
}

/// Sample threads have no real recipient, so the thread id is stored as
/// `recipient_id`. Sync rules return rows to their sender.
String sampleThreadRecipientId(String threadId) => threadId;

/// Saves one reply in a sample thread to local `direct_messages` (#1344).
///
/// The connector uploads the queued row, and sync returns it after reload.
/// Returns false when no database is bound or the queue belongs to someone else.
Future<bool> saveSampleThreadReply({
  required String threadId,
  required String messageId,
  required String body,
  required DateTime sentAt,
  String? senderId,
}) async {
  final database = _database;
  final sender = senderId ?? directMessageSenderId();
  if (database == null || sender == null) return false;
  try {
    return await enqueueIfQueueOwnedBy(
      database,
      sender,
      'INSERT OR REPLACE INTO direct_messages '
      '(id, sender_id, recipient_id, sender_name, body, created_at) '
      'VALUES (?, ?, ?, ?, ?, ?)',
      [
        messageId,
        sender,
        sampleThreadRecipientId(threadId),
        'You',
        body,
        sentAt.toUtc().toIso8601String(),
      ],
    );
  } catch (error, stack) {
    AppLogger.warning('Sample thread reply was not saved to PowerSync', error, stack);
    return false;
  }
}

/// Adds this sender's stored sample-thread replies to [threads].
Future<List<MessageThread>> withStoredSampleReplies(
  List<MessageThread> threads, {
  String? senderId,
}) async {
  final database = _database;
  final sender = senderId ?? directMessageSenderId();
  if (database == null || sender == null) return threads;
  final List<Map<String, dynamic>> rows;
  try {
    rows = await database.getAll(
      'SELECT id, recipient_id, body, created_at FROM direct_messages '
      'WHERE sender_id = ? ORDER BY created_at',
      [sender],
    );
  } catch (_) {
    return threads;
  }
  if (rows.isEmpty) return threads;
  return [
    for (final thread in threads)
      if (!thread.isSample)
        thread
      else
        _withReplies(thread, [
          for (final row in rows)
            if (row['recipient_id'] == thread.id) row,
        ]),
  ];
}

MessageThread _withReplies(MessageThread thread, List<Map<String, dynamic>> rows) {
  final existing = {for (final message in thread.messages) message.id};
  final replies = [
    for (final row in rows)
      if (!existing.contains(row['id']))
        DirectMessage(
          id: row['id']! as String,
          senderName: 'You',
          isFromMe: true,
          content: row['body'] as String? ?? '',
          sentAt:
              DateTime.tryParse(row['created_at'] as String? ?? '')?.toLocal() ?? DateTime.now(),
        ),
  ];
  if (replies.isEmpty) return thread;
  final last = replies.last;
  return thread.copyWith(
    messages: [...thread.messages, ...replies],
    previewSnippet: last.content,
    lastActivity: last.sentAt,
  );
}
