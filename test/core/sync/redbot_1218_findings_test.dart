import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:powersync/powersync.dart';
import 'package:refuge4serverpod/src/core/sync/feature_votes_powersync_bootstrap.dart';
import 'package:refuge4serverpod/src/core/sync/feature_votes_sync_schema.dart';
import 'package:refuge4serverpod/src/core/sync/gateway_powersync_connector.dart';
import 'package:refuge4serverpod/src/features/feedback/data/feature_votes_providers.dart';
import 'package:refuge4serverpod/src/features/feedback/data/powersync_feature_votes_repository.dart';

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group(
    'neiljaywarner/refuge#1218 Major: terminal upload rejections reach the vote failure state',
    () {
      test('a 422 refusal from the live connector is recorded and a later 2xx clears it', () async {
        final tempDir = Directory.systemTemp.createTempSync('belong_ps_reject_');
        addTearDown(() => tempDir.deleteSync(recursive: true));
        final authUids = StreamController<String?>.broadcast();
        addTearDown(authUids.close);
        var batchStatus = 422;

        final handle = (await bootstrapFeatureVotesPowerSync(
          flavor: .dev,
          backendMode: .powersync,
          endpointConfig: _endpoints,
          getIdToken: (uid) async => 'id-$uid',
          authUids: authUids.stream,
          databasePath: '${tempDir.path}/reject.db',
          httpClient: MockClient((request) async {
            if (request.url.path == '/api/auth/token') {
              return http.Response(jsonEncode({'token': 'jwt-test'}), 200);
            }
            return http.Response('{}', batchStatus);
          }),
        ))!;
        addTearDown(() => handle.dispose());

        final container = ProviderContainer();
        addTearDown(container.dispose);
        // Subscribe through the production provider before the first upload.
        container.listen(featureVotesUploadFailureProvider, (_, _) {});

        authUids.add('member-a');
        await _until(() async {
          final owner = await handle.database.getOptional('SELECT uid FROM sync_owner');
          return owner?['uid'] == 'member-a';
        });
        await handle.database.execute(
          'INSERT INTO feature_votes (id, votes, voter_ids, updated_at) VALUES (?, ?, ?, ?)',
          ['rejected-feature', 1, '["member-a"]', '2026-12-28T00:00:00.000Z'],
        );

        await _until(() => container.read(featureVotesUploadFailureProvider) != null);
        final failure = container.read(featureVotesUploadFailureProvider)!;
        expect(failure.statusCode, 422);
        expect(failure.featureIds, ['rejected-feature']);

        batchStatus = 200;
        await handle.database.execute(
          'INSERT INTO feature_votes (id, votes, voter_ids, updated_at) VALUES (?, ?, ?, ?)',
          ['accepted-feature', 1, '["member-a"]', '2026-12-28T00:00:00.000Z'],
        );
        await _until(() => container.read(featureVotesUploadFailureProvider) == null);
      });
    },
  );

  group('neiljaywarner/refuge#1218 Major question: fresh replica tally', () {
    late Directory tempDir;
    late PowerSyncDatabase database;

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('belong_ps_fresh_');
      database = PowerSyncDatabase(
        schema: Schema([...featureVotesSyncSchema.tables, syncOwnerTable]),
        path: '${tempDir.path}/fresh.db',
      );
      await database.initialize();
      await database.execute('INSERT INTO sync_owner (id, uid) VALUES (?, ?)', [
        'owner',
        'member-a',
      ]);
    });

    tearDown(() async {
      await database.close();
      tempDir.deleteSync(recursive: true);
    });

    test('a vote before the first download is refused and queues nothing', () async {
      expect(database.currentStatus.hasSynced, isNot(true));
      final repo = PowerSyncFeatureVotesRepository.synced(
        database: database,
        requireSyncOwner: true,
      );
      await expectLater(
        repo.vote(featureId: 'feature-1', voterId: 'member-a', wantVoted: true),
        throwsStateError,
      );
      expect(await database.getNextCrudTransaction(), isNull);
      expect(await database.getOptional('SELECT id FROM feature_votes'), isNull);
    });

    test('a vote is saved once the first download has completed', () async {
      final repo = PowerSyncFeatureVotesRepository.synced(
        database: database,
        requireSyncOwner: true,
        hasCompletedFirstSync: () => true,
      );
      final voted = await repo.vote(featureId: 'feature-1', voterId: 'member-a', wantVoted: true);
      expect(voted.votes, 1);
    });

    Future<void> completeFullSync({int? priority}) async {
      await database.execute(
        'INSERT OR REPLACE INTO ps_sync_state (priority, last_synced_at) VALUES (?, ?)',
        [
          priority ?? StreamPriority.fullSyncPriority.priorityNumber,
          DateTime.now().microsecondsSinceEpoch,
        ],
      );
      // Reopen so the SDK loads the persisted sync status, as on an app restart.
      await database.close();
      database = PowerSyncDatabase(
        schema: Schema([...featureVotesSyncSchema.tables, syncOwnerTable]),
        path: '${tempDir.path}/fresh.db',
      );
      await database.initialize();
    }

    Future<List<Object?>> priorityStatus() async {
      final row = await database.getOptional('SELECT powersync_offline_sync_status() AS status');
      final status = jsonDecode(row!['status']! as String) as Map<String, Object?>;
      return status['priority_status']! as List<Object?>;
    }

    test('a vote is saved through the default path after a full sync', () async {
      await completeFullSync();
      expect(database.currentStatus.hasSynced, isTrue);
      expect(await priorityStatus(), contains(containsPair('has_synced', true)));
      final repo = PowerSyncFeatureVotesRepository.synced(
        database: database,
        requireSyncOwner: true,
      );
      final voted = await repo.vote(featureId: 'feature-1', voterId: 'member-a', wantVoted: true);
      expect(voted.votes, 1);
      expect((await repo.readVote('feature-1'))?.voterIds, ['member-a']);
      expect(await database.getNextCrudTransaction(), isNotNull);
    });

    test('a partial sync does not allow a vote through the default path', () async {
      await completeFullSync(priority: 1);
      final repo = PowerSyncFeatureVotesRepository.synced(
        database: database,
        requireSyncOwner: true,
      );
      await expectLater(
        repo.vote(featureId: 'feature-1', voterId: 'member-a', wantVoted: true),
        throwsStateError,
      );
      expect(await database.getNextCrudTransaction(), isNull);
    });

    test(
      'clearing the replica on member switch resets offline sync status and blocks votes',
      () async {
        await completeFullSync();
        final repo = PowerSyncFeatureVotesRepository.synced(
          database: database,
          requireSyncOwner: true,
        );
        await repo.vote(featureId: 'feature-1', voterId: 'member-a', wantVoted: true);
        expect(
          await priorityStatus(),
          contains(
            allOf(
              containsPair('priority', StreamPriority.fullSyncPriority.priorityNumber),
              containsPair('has_synced', true),
            ),
          ),
        );

        await database.writeTransaction((tx) async {
          await tx.execute('SELECT powersync_clear(0)');
          await tx.execute('DELETE FROM sync_owner');
          await tx.execute('INSERT INTO sync_owner (id, uid) VALUES (?, ?)', ['owner', 'member-b']);
        });
        final cleared = await priorityStatus();
        expect(
          cleared.whereType<Map<Object?, Object?>>().any((entry) => entry['has_synced'] == true),
          isFalse,
        );

        await expectLater(
          repo.vote(featureId: 'feature-1', voterId: 'member-b', wantVoted: true),
          throwsStateError,
        );
        expect(await database.getNextCrudTransaction(), isNull);
        expect(await database.getOptional('SELECT id FROM feature_votes'), isNull);
      },
    );

    test('repositories that do not require the sync owner keep voting offline', () async {
      final repo = PowerSyncFeatureVotesRepository.synced(database: database);
      final voted = await repo.vote(featureId: 'feature-1', voterId: 'member-a', wantVoted: true);
      expect(voted.votes, 1);
    });
  });

  group('neiljaywarner/refuge#1218 Major question: cross-tab owner', () {
    test('a connector does not upload a queue another member now owns', () async {
      final tempDir = Directory.systemTemp.createTempSync('belong_ps_owner_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final database = PowerSyncDatabase(
        schema: Schema([...featureVotesSyncSchema.tables, syncOwnerTable]),
        path: '${tempDir.path}/owner.db',
      );
      await database.initialize();
      addTearDown(database.close);

      var batchCalls = 0;
      final connector = GatewayPowerSyncConnector(
        gatewayBaseUrl: 'https://gateway.example.test',
        powerSyncUrl: 'https://sync.invalid',
        getIdToken: () async => 'id-member-a',
        expectedOwnerUid: 'member-a',
        httpClient: MockClient((request) async {
          if (request.url.path == '/api/auth/token') {
            return http.Response(jsonEncode({'token': 'jwt-a'}), 200);
          }
          batchCalls++;
          return http.Response('{}', 200);
        }),
      );
      addTearDown(connector.close);

      // Another tab switched the shared database to member B and queued B's vote.
      await database.execute('INSERT INTO sync_owner (id, uid) VALUES (?, ?)', [
        'owner',
        'member-b',
      ]);
      await database.execute(
        'INSERT INTO feature_votes (id, votes, voter_ids, updated_at) VALUES (?, ?, ?, ?)',
        ['vote-from-b', 1, '["member-b"]', '2026-12-28T00:00:00.000Z'],
      );

      await expectLater(connector.uploadData(database), throwsA(anything));
      expect(batchCalls, 0);
      expect(await database.getNextCrudTransaction(), isNotNull);

      // Once this connector's member owns the queue again, the upload proceeds.
      await database.execute('DELETE FROM sync_owner');
      await database.execute('INSERT INTO sync_owner (id, uid) VALUES (?, ?)', [
        'owner',
        'member-a',
      ]);
      await connector.uploadData(database);
      expect(batchCalls, 1);
      expect(await database.getNextCrudTransaction(), isNull);
    });
  });

  group('neiljaywarner/refuge#1218 Minor: Saved Posts bootstrap independence', () {
    test('opens the shared database when only Saved Posts uses PowerSync', () async {
      final tempDir = Directory.systemTemp.createTempSync('belong_ps_saved_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final handle = await bootstrapFeatureVotesPowerSync(
        flavor: .dev,
        backendMode: .firestore,
        savedPostsBackendMode: .powersync,
        endpointConfig: _endpoints,
        getIdToken: (_) async => null,
        authUids: const Stream.empty(),
        databasePath: '${tempDir.path}/saved.db',
      );
      expect(handle, isNotNull);
      addTearDown(() => handle!.dispose());
    });

    test('stays closed when neither feature uses PowerSync', () async {
      var opened = false;
      final handle = await bootstrapFeatureVotesPowerSync(
        flavor: .dev,
        backendMode: .firestore,
        savedPostsBackendMode: .firestore,
        endpointConfig: _endpoints,
        openDatabase: ({required schema, required path}) {
          opened = true;
          return PowerSyncDatabase(schema: schema, path: path);
        },
      );
      expect(handle, isNull);
      expect(opened, isFalse);
    });

    test('production never opens the database for Saved Posts', () async {
      var opened = false;
      final handle = await bootstrapFeatureVotesPowerSync(
        flavor: .prod,
        backendMode: .firestore,
        savedPostsBackendMode: .powersync,
        endpointConfig: _endpoints,
        openDatabase: ({required schema, required path}) {
          opened = true;
          return PowerSyncDatabase(schema: schema, path: path);
        },
      );
      expect(handle, isNull);
      expect(opened, isFalse);
    });
  });

  group('neiljaywarner/refuge#1223 Major: two tabs signed in as different members', () {
    test('the tab that owns the shared queue uploads it while the other tab stays open', () async {
      final tempDir = Directory.systemTemp.createTempSync('belong_ps_two_tabs_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final path = '${tempDir.path}/two-tabs.db';
      final uploads = <({String? authorization, String body})>[];

      MockClient client() => MockClient((request) async {
        if (request.url.path == '/api/auth/token') {
          final idToken = (jsonDecode(request.body) as Map)['firebaseIdToken'];
          return http.Response(jsonEncode({'token': 'jwt-$idToken'}), 200);
        }
        uploads.add((authorization: request.headers['authorization'], body: request.body));
        return http.Response('{}', 200);
      });

      Future<FeatureVotesPowerSyncHandle> openTab(Stream<String?> authUids) async =>
          (await bootstrapFeatureVotesPowerSync(
            flavor: .dev,
            backendMode: .powersync,
            endpointConfig: _endpoints,
            getIdToken: (uid) async => 'id-$uid',
            authUids: authUids,
            databasePath: path,
            httpClient: client(),
            // The VM is not web; stand in for browser tabs sharing one sync worker.
            sharedTabDrain: true,
          ))!;

      Future<String?> ownerOf(PowerSyncDatabase database) async =>
          (await database.getOptional('SELECT uid FROM sync_owner'))?['uid'] as String?;

      // Tab A connected first, so on web the shared sync worker uploads through tab A's connector.
      final tabAAuth = StreamController<String?>.broadcast();
      addTearDown(tabAAuth.close);
      final tabA = await openTab(tabAAuth.stream);
      addTearDown(tabA.dispose);
      tabAAuth.add('member-a');
      await _until(() async => await ownerOf(tabA.database) == 'member-a');

      // Tab B signs in as member B while tab A stays signed in as member A.
      final tabBAuth = StreamController<String?>.broadcast();
      addTearDown(tabBAuth.close);
      final tabB = await openTab(tabBAuth.stream);
      addTearDown(tabB.dispose);
      tabBAuth.add('member-b');
      await _until(() async => await ownerOf(tabB.database) == 'member-b');
      // Stand in for the web shared sync worker, which uploads only through the tab that
      // connected first (tab A). Tab B stays open and signed in as member B.
      await tabB.database.disconnect();

      final repo = PowerSyncFeatureVotesRepository.synced(
        database: tabB.database,
        requireSyncOwner: true,
        hasCompletedFirstSync: () => true,
      );
      await repo.vote(featureId: 'vote-from-b', voterId: 'member-b', wantVoted: true);
      expect(await tabB.database.getNextCrudTransaction(), isNotNull);

      await _until(() async => await tabB.database.getNextCrudTransaction() == null);
      expect(uploads, isNotEmpty);
      for (final upload in uploads) {
        expect(upload.authorization, 'Bearer jwt-id-member-b');
        expect(upload.body, contains('vote-from-b'));
      }
      expect(await ownerOf(tabA.database), 'member-b');
    });
  });

  group('neiljaywarner/refuge#1223 Minor: stored upload outcome follows the active member', () {
    test('a member change clears the previous member\'s stored rejection', () async {
      final tempDir = Directory.systemTemp.createTempSync('belong_ps_reset_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final authUids = StreamController<String?>.broadcast();
      addTearDown(authUids.close);
      addTearDown(() => latestFeatureVotesUploadFailure = null);

      final handle = (await bootstrapFeatureVotesPowerSync(
        flavor: .dev,
        backendMode: .powersync,
        endpointConfig: _endpoints,
        getIdToken: (uid) async => 'id-$uid',
        authUids: authUids.stream,
        databasePath: '${tempDir.path}/reset.db',
        httpClient: MockClient((request) async {
          if (request.url.path == '/api/auth/token') {
            return http.Response(jsonEncode({'token': 'jwt-test'}), 200);
          }
          return http.Response('{}', 422);
        }),
      ))!;
      addTearDown(() => handle.dispose());

      Future<String?> owner() async =>
          (await handle.database.getOptional('SELECT uid FROM sync_owner'))?['uid'] as String?;

      authUids.add('member-a');
      await _until(() async => await owner() == 'member-a');
      await handle.database.execute(
        'INSERT INTO feature_votes (id, votes, voter_ids, updated_at) VALUES (?, ?, ?, ?)',
        ['rejected-feature', 1, '["member-a"]', '2026-12-28T00:00:00.000Z'],
      );
      await _until(() => latestFeatureVotesUploadFailure != null);

      authUids.add('member-b');
      await _until(() async => await owner() == 'member-b');
      expect(latestFeatureVotesUploadFailure, isNull);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(featureVotesUploadFailureProvider), isNull);
    });
  });
}
