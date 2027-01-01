import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:powersync/powersync.dart';
import 'package:refuge4serverpod/src/core/sync/gateway_powersync_connector.dart';
import 'package:refuge4serverpod/src/core/sync/saved_posts_sync_schema.dart';
import 'package:refuge4serverpod/src/features/messages/data/powersync_direct_message_store.dart';
import 'package:refuge4serverpod/src/features/messages/domain/message_thread.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late PowerSyncDatabase database;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('direct-messages-sync-');
    database = PowerSyncDatabase(schema: refugeSyncSchemaFor(), path: '${tempDir.path}/dm.db');
    await database.initialize();
    bindDirectMessagesDatabase(database);
  });

  tearDown(() async {
    resetDirectMessagesDatabase();
    await database.close();
    await tempDir.delete(recursive: true);
  });

  test('client schema syncs direct_messages with the server columns', () {
    final table = refugeSyncSchemaFor().tables.firstWhere((t) => t.name == 'direct_messages');
    expect(table.localOnly, isFalse);
    expect(
      table.columns.map((c) => c.name),
      containsAll(['sender_id', 'recipient_id', 'sender_name', 'body', 'created_at']),
    );
  });

  test('a sample thread reply is stored and queued for upload', () async {
    final saved = await saveSampleThreadReply(
      threadId: 'thread-welcome',
      messageId: 'msg-reply-1',
      body: 'Thank you, Marty.',
      sentAt: DateTime.utc(2027, 1, 1, 18),
      senderId: 'demo-preprod-member',
    );
    expect(saved, isTrue);

    final row = await database.get('SELECT * FROM direct_messages WHERE id = ?', ['msg-reply-1']);
    expect(row['sender_id'], 'demo-preprod-member');
    expect(row['recipient_id'], 'thread-welcome');
    expect(row['body'], 'Thank you, Marty.');

    final queued = await database.getAll(
      r"SELECT data FROM ps_crud WHERE json_extract(data, '$.type') = 'direct_messages'",
    );
    expect(queued, hasLength(1));
    final data = jsonDecode(queued.single['data']! as String) as Map<String, dynamic>;
    expect(data['id'], 'msg-reply-1');
  });

  test('stored replies return to their own sample thread and sender only', () async {
    await saveSampleThreadReply(
      threadId: 'thread-welcome',
      messageId: 'msg-reply-2',
      body: 'Glad to be here.',
      sentAt: DateTime.utc(2027, 1, 1, 18),
      senderId: 'member-a',
    );
    final restored = await withStoredSampleReplies(
      MessageThread.sampleThreads(),
      senderId: 'member-a',
    );
    final welcome = restored.firstWhere((t) => t.id == 'thread-welcome');
    expect(welcome.messages.last.content, 'Glad to be here.');
    expect(welcome.messages.last.isFromMe, isTrue);
    expect(welcome.previewSnippet, 'Glad to be here.');
    expect(restored.firstWhere((t) => t.id == 'thread-board-games').messages, hasLength(1));

    final other = await withStoredSampleReplies(
      MessageThread.sampleThreads(),
      senderId: 'member-b',
    );
    expect(other.firstWhere((t) => t.id == 'thread-welcome').messages, hasLength(1));
  });

  test('nothing is saved without a bound database or a sender', () async {
    expect(
      await saveSampleThreadReply(
        threadId: 'thread-welcome',
        messageId: 'msg-reply-3',
        body: 'No sender',
        sentAt: DateTime.utc(2027),
      ),
      isFalse,
    );
    resetDirectMessagesDatabase();
    expect(
      await saveSampleThreadReply(
        threadId: 'thread-welcome',
        messageId: 'msg-reply-4',
        body: 'No database',
        sentAt: DateTime.utc(2027),
        senderId: 'member-a',
      ),
      isFalse,
    );
  });

  test('the connector knows direct_messages is an upload table', () {
    // The upload allowlist is private, so check the source contract instead.
    final source = File('lib/src/core/sync/gateway_powersync_connector.dart').readAsStringSync();
    final allowlist = source.substring(source.indexOf('_uploadTables = {'));
    expect(allowlist.substring(0, allowlist.indexOf('};')), contains("'direct_messages'"));
    expect(GatewayPowerSyncConnector, isNotNull);
  });
}
