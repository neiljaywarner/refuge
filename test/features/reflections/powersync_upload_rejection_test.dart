import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:powersync/powersync.dart';
import 'package:refuge4serverpod/src/core/sync/gateway_powersync_connector.dart';
import 'package:refuge4serverpod/src/core/sync/powersync_upload_rejection.dart';
import 'package:refuge4serverpod/src/core/sync/saved_posts_sync_schema.dart';
import 'package:refuge4serverpod/src/features/auth/domain/preprod_demo_account.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/post.dart';
import 'package:refuge4serverpod/src/features/reflections/presentation/reflection_composer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late PowerSyncDatabase database;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('upload-reject-');
    database = PowerSyncDatabase(schema: refugeSyncSchemaFor(), path: '${tempDir.path}/reject.db');
    await database.initialize();
  });

  tearDown(() async {
    preProdDemoSessionStore.clear();
    await database.close();
    await tempDir.delete(recursive: true);
  });

  Future<void> insertPost(String id, String content) => database.execute(
    'INSERT INTO belong_posts (id, author_id, space_key, data, created_at) VALUES (?, ?, ?, ?, ?)',
    [
      id,
      'member-a',
      'general_chat',
      jsonEncode({'id': id, 'content': content, 'authorName': 'Community member'}),
      '2026-12-30T00:00:00.000Z',
    ],
  );

  test('a 422 on a belong_posts insert is reported and does not block later votes', () async {
    await insertPost('post-rejected', 'Please keep these words.');
    await database.execute(
      'INSERT INTO feature_votes (id, votes, voter_ids, updated_at) VALUES (?, ?, ?, ?)',
      ['vote-after', 1, '[]', ''],
    );

    final bodies = <String>[];
    GatewayUploadFailure? seen;
    final connector = GatewayPowerSyncConnector(
      gatewayBaseUrl: 'https://gateway.example.test',
      powerSyncUrl: 'https://gateway.example.test',
      getIdToken: () async => 'id-token',
      onUploadRejected: (failure) => seen = failure,
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/api/auth/token')) {
          return http.Response(jsonEncode({'token': 'sync-jwt'}), 200);
        }
        bodies.add(request.body);
        if (request.body.contains('post-rejected') && request.body.contains('PUT')) {
          return http.Response('{"error":"refused"}', 422);
        }
        return http.Response('{"applied":1}', 200);
      }),
    );

    await expectLater(
      connector.uploadData(database),
      throwsA(isA<GatewayUploadRejectedException>()),
    );
    expect(seen?.statusCode, 422);
    expect(seen?.entries.single.table, 'belong_posts');
    expect(seen?.entries.single.id, 'post-rejected');
    expect(seen?.entries.single.content, 'Please keep these words.');

    final bus = PowerSyncUploadRejectionBus();
    final events = <PowerSyncRejectedWrite>[];
    final sub = bus.events.listen(events.add);
    await handlePowerSyncUploadRejected(database, seen!, demoSession: false, bus: bus);
    await Future<void>.delayed(Duration.zero);
    expect(events.single.content, 'Please keep these words.');
    expect(
      await database.getOptional('SELECT id FROM belong_posts WHERE id = ?', ['post-rejected']),
      isNotNull,
    );
    final queued = await database.getNextCrudTransaction();
    expect(queued?.crud.any((entry) => entry.op.toJson() == 'DELETE') ?? false, isFalse);

    await connector.uploadData(database);
    expect(bodies.any((body) => body.contains('vote-after')), isTrue);
    expect(await database.getNextCrudTransaction(), isNull);
    await sub.cancel();
  });

  test('a demo 403 does not publish a rejection or remove the local post', () async {
    await insertPost('demo-post', 'Demo words stay here.');
    final bus = PowerSyncUploadRejectionBus();
    final events = <PowerSyncRejectedWrite>[];
    final sub = bus.events.listen(events.add);
    await handlePowerSyncUploadRejected(
      database,
      const GatewayUploadFailure(
        statusCode: 403,
        featureIds: ['demo-post'],
        entries: [GatewayUploadCrud(table: 'belong_posts', id: 'demo-post', op: 'PUT')],
      ),
      demoSession: true,
      bus: bus,
    );
    await Future<void>.delayed(Duration.zero);
    expect(events, isEmpty);
    expect(
      await database.getOptional('SELECT id FROM belong_posts WHERE id = ?', ['demo-post']),
      isNotNull,
    );
    await sub.cancel();
  });

  testWidgets('a refused reflection restores the composer text', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReflectionComposer(
            selectedSpace: 'general_chat',
            primaryColor: Colors.teal,
            isContrast: false,
            onSubmit: ({
              required String content,
              required String toneTag,
              String? specialInterestTag,
              String? imageUrl,
            }) async => PostPublishStatus.confirmed,
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('reflection_composer_input')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('reflection_composer_input')), 'Words to keep');
    await tester.tap(find.byKey(const Key('publish_reflection_button')));
    await tester.pumpAndSettle();
    expect(find.text('Words to keep'), findsNothing);

    powerSyncUploadRejectionBus.publish(
      const PowerSyncRejectedWrite(
        table: 'belong_posts',
        id: 'post-rejected',
        content: 'Words to keep',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Words to keep'), findsOneWidget);
    expect(find.text('This reflection was not saved. Your words are still here.'), findsOneWidget);
  });

  testWidgets('a refused reflection does not replace text the member already typed', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReflectionComposer(
            selectedSpace: 'general_chat',
            primaryColor: Colors.teal,
            isContrast: false,
            onSubmit: ({
              required String content,
              required String toneTag,
              String? specialInterestTag,
              String? imageUrl,
            }) async => PostPublishStatus.confirmed,
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('reflection_composer_input')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('reflection_composer_input')), 'First draft');
    await tester.tap(find.byKey(const Key('publish_reflection_button')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('reflection_composer_input')), 'Newer words');

    powerSyncUploadRejectionBus.publish(
      const PowerSyncRejectedWrite(
        table: 'belong_posts',
        id: 'post-rejected-new-text',
        content: 'First draft',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Newer words'), findsOneWidget);
    expect(find.text('First draft'), findsNothing);
    expect(
      powerSyncUploadRejectionBus.pending.map((write) => write.id),
      contains('post-rejected-new-text'),
    );

    await tester.enterText(find.byKey(const Key('reflection_composer_input')), '');
    await tester.pumpAndSettle();
    expect(find.text('First draft'), findsOneWidget);
    powerSyncUploadRejectionBus.consume(
      const PowerSyncRejectedWrite(
        table: 'belong_posts',
        id: 'post-rejected-new-text',
        content: 'First draft',
      ),
    );
  });

  test('a rejected PATCH keeps the previously synced post', () async {
    await insertPost('post-kept', 'Already synced.');
    final bus = PowerSyncUploadRejectionBus();
    await handlePowerSyncUploadRejected(
      database,
      const GatewayUploadFailure(
        statusCode: 422,
        featureIds: ['post-kept'],
        entries: [
          GatewayUploadCrud(
            table: 'belong_posts',
            id: 'post-kept',
            op: 'PATCH',
            content: 'Already synced.',
          ),
        ],
      ),
      demoSession: false,
      bus: bus,
    );
    expect(
      await database.getOptional('SELECT id FROM belong_posts WHERE id = ?', ['post-kept']),
      isNotNull,
    );
    expect(bus.pending.single.id, 'post-kept');
  });
}
