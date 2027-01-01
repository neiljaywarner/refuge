import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:powersync/powersync.dart';
import 'package:refuge4serverpod/src/core/sync/feature_votes_powersync_bootstrap.dart';
import 'package:refuge4serverpod/src/core/sync/feature_votes_sync_schema.dart';
import 'package:refuge4serverpod/src/core/sync/gateway_powersync_connector.dart';
import 'package:refuge4serverpod/src/core/sync/saved_posts_sync_schema.dart';

const _endpoints = RefugeSyncEndpointConfig(
  gatewayBaseUrl: 'https://gateway.example.test',
  powerSyncUrl: 'https://sync.invalid',
);

Future<void> _until(FutureOr<bool> Function() done) async {
  final deadline = DateTime.now().add(const Duration(seconds: 15));
  while (!await done()) {
    if (DateTime.now().isAfter(deadline)) fail('Timed out');
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
}

Future<void> _insertVote(PowerSyncDatabase database) => database.execute(
  'INSERT INTO feature_votes (id, votes, voter_ids, updated_at) VALUES (?, ?, ?, ?)',
  ['stalled-vote', 1, '["member-a"]', '2026-12-28T00:00:00.000Z'],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  setUp(() => tempDir = Directory.systemTemp.createTempSync('belong_ps_shutdown_'));
  tearDown(() => tempDir.deleteSync(recursive: true));

  for (final stall in ['token', 'batch']) {
    test('dispose cancels a drain stalled in $stall and releases its lease', () async {
      final authUids = StreamController<String?>.broadcast();
      addTearDown(authUids.close);
      final gate = Completer<void>();
      var stallEnabled = false;
      var stalled = false;
      var batchCalls = 0;
      final path = '${tempDir.path}/shutdown.db';

      final handle = (await bootstrapFeatureVotesPowerSync(
        flavor: .dev,
        backendMode: .powersync,
        endpointConfig: _endpoints,
        getIdToken: (uid) async {
          if (stallEnabled && stall == 'token') {
            stalled = true;
            await gate.future;
          }
          return 'id-$uid';
        },
        authUids: authUids.stream,
        databasePath: path,
        sharedTabDrain: true,
        shutdownDrainTimeout: const Duration(milliseconds: 50),
        httpClient: MockClient((request) async {
          if (request.url.path == '/api/auth/token') {
            return http.Response(jsonEncode({'token': 'jwt-test'}), 200);
          }
          batchCalls++;
          if (stallEnabled && stall == 'batch') {
            stalled = true;
            await gate.future;
          }
          return http.Response('{}', 200);
        }),
      ))!;

      var disposed = false;
      addTearDown(() async {
        if (!gate.isCompleted) gate.complete();
        if (!disposed) await handle.dispose();
      });
      // Queue the vote before sign-in so the first credential request stalls too.
      await handle.database.execute('INSERT INTO sync_owner (id, uid) VALUES (?, ?)', [
        'owner',
        'member-a',
      ]);
      await _insertVote(handle.database);
      stallEnabled = true;
      authUids.add('member-a');
      await _until(() => stalled);
      await _until(() async {
        final lock = await handle.database.getOptional(
          'SELECT holder FROM sync_upload_lock WHERE id = 1',
        );
        return lock?['holder'] != null;
      });

      await handle.dispose().timeout(const Duration(seconds: 5));
      disposed = true;
      expect(handle.database.closed, isTrue);
      final callsAtClose = batchCalls;

      gate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(batchCalls, callsAtClose);

      final reopened = PowerSyncDatabase(
        schema: Schema([...refugeSyncSchemaFor().tables, syncOwnerTable]),
        path: path,
      );
      await reopened.initialize();
      try {
        final lock = await reopened.getOptional('SELECT holder FROM sync_upload_lock WHERE id = 1');
        expect(lock?['holder'], isNull);
        expect(await reopened.getNextCrudTransaction(), isNotNull);
      } finally {
        await reopened.close();
      }
    });
  }

  test('credential retrieval times out and leaves the vote queued for retry', () async {
    final database = PowerSyncDatabase(
      schema: Schema([...featureVotesSyncSchema.tables, syncOwnerTable]),
      path: '${tempDir.path}/timeout.db',
    );
    await database.initialize();
    addTearDown(database.close);
    final gate = Completer<void>();
    var stallToken = true;
    var batchCalls = 0;
    final connector = GatewayPowerSyncConnector(
      gatewayBaseUrl: 'https://gateway.example.test',
      powerSyncUrl: 'https://sync.invalid',
      requestTimeout: const Duration(milliseconds: 50),
      getIdToken: () async {
        if (stallToken) await gate.future;
        return 'id-member-a';
      },
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/auth/token') {
          return http.Response(jsonEncode({'token': 'jwt-test'}), 200);
        }
        batchCalls++;
        return http.Response('{}', 200);
      }),
    );
    addTearDown(connector.close);
    await _insertVote(database);

    await expectLater(connector.uploadData(database), throwsA(isA<TimeoutException>()));
    expect(batchCalls, 0);
    expect(await database.getNextCrudTransaction(), isNotNull);
    final lock = await database.getOptional('SELECT holder FROM sync_upload_lock WHERE id = 1');
    expect(lock?['holder'], isNull);

    stallToken = false;
    gate.complete();
    await connector.uploadData(database);
    expect(batchCalls, 1);
    expect(await database.getNextCrudTransaction(), isNull);
  });
}
