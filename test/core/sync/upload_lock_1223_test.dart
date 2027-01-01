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

Future<void> _insertVote(PowerSyncDatabase database, String id) => database.execute(
  'INSERT INTO feature_votes (id, votes, voter_ids, updated_at) VALUES (?, ?, ?, ?)',
  [id, 1, '["member-a"]', '2026-12-28T00:00:00.000Z'],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late PowerSyncDatabase database;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('belong_ps_lock_');
    database = PowerSyncDatabase(
      schema: Schema([...featureVotesSyncSchema.tables, syncOwnerTable]),
      path: '${tempDir.path}/lock.db',
    );
    await database.initialize();
    await database.execute('INSERT INTO sync_owner (id, uid) VALUES (?, ?)', ['owner', 'member-a']);
  });

  tearDown(() async {
    await database.close();
    tempDir.deleteSync(recursive: true);
  });

  GatewayPowerSyncConnector connector({
    Future<String?> Function()? getIdToken,
    required List<String> batches,
  }) {
    final created = GatewayPowerSyncConnector(
      gatewayBaseUrl: 'https://gateway.example.test',
      powerSyncUrl: 'https://sync.invalid',
      getIdToken: getIdToken ?? () async => 'id-member-a',
      expectedOwnerUid: 'member-a',
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/auth/token') {
          return http.Response(jsonEncode({'token': 'jwt-a'}), 200);
        }
        batches.add(request.body);
        return http.Response('{}', 200);
      }),
    );
    addTearDown(created.close);
    return created;
  }

  group('neiljaywarner/refuge#1223 Critical: web-safe upload lock token', () {
    test('the random bound stays positive on the JavaScript runtime', () {
      // JavaScript bitwise shifts are 32-bit, so `1 << 32` is 0 there.
      expect(uploadLockRandomBound, greaterThan(0));
      expect(uploadLockRandomBound, lessThanOrEqualTo(0x7fffffff));
      expect(
        File('lib/src/core/sync/gateway_powersync_connector.dart').readAsStringSync(),
        isNot(contains('nextInt(1 << 32)')),
      );
    });

    test('claiming the upload lock uploads the queued vote and releases the lock', () async {
      final batches = <String>[];
      await _insertVote(database, 'lock-token');
      await connector(batches: batches).uploadData(database);
      expect(batches, hasLength(1));
      final lock = await database.getOptional('SELECT holder FROM sync_upload_lock WHERE id = 1');
      expect(lock?['holder'], isNull);
    });
  });

  group('neiljaywarner/refuge#1223 Major: lock ownership after credential retrieval', () {
    test('an uploader that lost the lock while fetching credentials does not resend', () async {
      final credentialsGate = Completer<void>();
      var tokenCalls = 0;
      final slowBatches = <String>[];
      final slow = connector(
        batches: slowBatches,
        getIdToken: () async {
          tokenCalls++;
          await credentialsGate.future;
          return 'id-member-a';
        },
      );
      final fastBatches = <String>[];
      final fast = connector(batches: fastBatches);

      await _insertVote(database, 'first-vote');
      final slowUpload = slow.uploadData(database);
      await _until(() => tokenCalls > 0);

      // The slow uploader stalls past its lease; another uploader takes the lock and
      // uploads the first vote, then a second vote queued after it.
      await database.execute('UPDATE sync_upload_lock SET expires_at = 0 WHERE id = 1');
      await fast.uploadData(database);
      await _insertVote(database, 'second-vote');
      await fast.uploadData(database);
      expect(fastBatches, hasLength(2));
      expect(fastBatches.first, contains('first-vote'));
      expect(fastBatches.last, contains('second-vote'));

      credentialsGate.complete();
      await expectLater(slowUpload, throwsA(isA<GatewayAuthException>()));
      expect(slowBatches, isEmpty);
    });
  });

  group('neiljaywarner/refuge#1223 RedBot Major: shared-tab drain only where tabs share', () {
    Future<FeatureVotesPowerSyncHandle> boot(
      Stream<String?> authUids, {
      bool? sharedTabDrain,
    }) async {
      final handle = (await bootstrapFeatureVotesPowerSync(
        flavor: .dev,
        backendMode: .powersync,
        endpointConfig: _endpoints,
        getIdToken: (uid) async => 'id-$uid',
        authUids: authUids,
        databasePath: '${tempDir.path}/boot-${sharedTabDrain ?? 'default'}.db',
        sharedTabDrain: sharedTabDrain ?? false,
        httpClient: MockClient((request) async {
          if (request.url.path == '/api/auth/token') {
            return http.Response(jsonEncode({'token': 'jwt-test'}), 200);
          }
          return http.Response('{}', 200);
        }),
      ))!;
      addTearDown(() => handle.dispose());
      return handle;
    }

    test('no periodic drain timer starts off web', () async {
      final authUids = StreamController<String?>.broadcast();
      addTearDown(authUids.close);
      final handle = await boot(authUids.stream);
      authUids.add('member-a');
      await _until(() async {
        final owner = await handle.database.getOptional('SELECT uid FROM sync_owner');
        return owner?['uid'] == 'member-a';
      });
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(handle.debugOwnedQueueTimerActive, isFalse);
    });

    test('the periodic drain timer starts when tabs share a sync worker', () async {
      final authUids = StreamController<String?>.broadcast();
      addTearDown(authUids.close);
      final handle = await boot(authUids.stream, sharedTabDrain: true);
      authUids.add('member-a');
      await _until(() => handle.debugOwnedQueueTimerActive);
    });
  });

  group('neiljaywarner/refuge#1223 Major: queued writes after a member claim', () {
    test('claiming the queue uploads writes queued earlier without a new edit', () async {
      final authUids = StreamController<String?>.broadcast();
      addTearDown(authUids.close);
      final batches = <String>[];
      final handle = (await bootstrapFeatureVotesPowerSync(
        flavor: .dev,
        backendMode: .powersync,
        endpointConfig: _endpoints,
        getIdToken: (uid) async => 'id-$uid',
        authUids: authUids.stream,
        databasePath: '${tempDir.path}/claim.db',
        // No periodic drain, as on native platforms.
        sharedTabDrain: false,
        httpClient: MockClient((request) async {
          if (request.url.path == '/api/auth/token') {
            return http.Response(jsonEncode({'token': 'jwt-test'}), 200);
          }
          batches.add(request.body);
          return http.Response('{}', 200);
        }),
      ))!;
      addTearDown(() => handle.dispose());

      // Member B already owns the shared queue, and a write was queued while no
      // connector of B's was uploading (for example, another member's tab held the worker).
      await handle.database.execute('INSERT INTO sync_owner (id, uid) VALUES (?, ?)', [
        'owner',
        'member-b',
      ]);
      await _insertVote(handle.database, 'queued-before-claim');

      authUids.add('member-b');
      await _until(() async => await handle.database.getNextCrudTransaction() == null);
      expect(batches.single, contains('queued-before-claim'));
      expect(handle.debugOwnedQueueTimerActive, isFalse);
    });
  });
}
