import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:powersync/powersync.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/core/config/feature_votes_backend_mode.dart';
import 'package:refuge4serverpod/src/core/sync/feature_votes_sync_schema.dart';
import 'package:refuge4serverpod/src/core/sync/gateway_powersync_connector.dart';
import 'package:refuge4serverpod/src/features/feedback/data/feature_votes_providers.dart';
import 'package:refuge4serverpod/src/features/feedback/data/feature_voting_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/data/firestore_feature_votes_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/data/powersync_feature_votes_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/presentation/refuge_feedback_and_voting_sheet.dart';

const _gateway = 'https://gateway.example.test';
const _powerSyncUrl = 'https://sync.example.test';
const _idToken = 'member-id-token-value';
const _syncJwt = 'eyJhbGciOiJub25lIn0.eyJleHAiOjE5OTk5OTk5OTl9.sig';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PowerSync Feature Votes fallback', () {
    test('no endpoint defines keep BackendMode.powersync on the in-memory adapter', () async {
      expect(RefugeSyncEndpointConfig.fromEnvironment(), isNull);
      final container = ProviderContainer(
        overrides: [backendModeProvider.overrideWithValue(BackendMode.powersync)],
      );
      addTearDown(container.dispose);
      final repo = container.read(featureVotesRepositoryProvider);
      expect(repo, isA<PowerSyncFeatureVotesRepository>());
      expect((repo as PowerSyncFeatureVotesRepository).usesLocalSyncStore, isFalse);
      final voted = await repo.vote(
        featureId: 'planned-google-sign-in',
        voterId: 'tester',
        wantVoted: true,
      );
      expect(voted.votes, 1);
      expect(voted.voterIds, ['tester']);
    });

    test('production flavor keeps Firestore even when PowerSync is requested', () {
      expect(
        resolveFeatureVotesBackendMode(define: 'powersync', isProduction: true),
        BackendMode.firestore,
      );
      final container = ProviderContainer(
        overrides: [appFlavorProvider.overrideWithValue(AppFlavor.prod)],
      );
      addTearDown(container.dispose);
      expect(container.read(backendModeProvider), BackendMode.firestore);
      expect(
        container.read(featureVotesRepositoryProvider),
        isA<FirestoreFeatureVotesRepository>(),
      );
    });
  });

  group('PowerSync Feature Votes local store', () {
    late Directory tempDir;
    late PowerSyncDatabase database;
    late PowerSyncFeatureVotesRepository repo;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('feature-votes-sync-');
      database = PowerSyncDatabase(
        schema: featureVotesSyncSchema,
        path: '${tempDir.path}/feature_votes.db',
      );
      await database.initialize();
      repo = PowerSyncFeatureVotesRepository.synced(
        database: database,
        clock: () => DateTime.utc(2026, 12, 26, 10),
      );
    });

    tearDown(() async {
      await database.close();
      await tempDir.delete(recursive: true);
    });

    test('list, read, vote, unvote, and checksum round-trip through SQLite', () async {
      expect(repo.usesLocalSyncStore, isTrue);
      expect(await repo.listVotes(), isEmpty);

      final first = await repo.vote(
        featureId: 'planned-google-sign-in',
        voterId: 'member-a',
        wantVoted: true,
      );
      expect(first.votes, 1);
      expect(first.voterIds, ['member-a']);
      expect(first.updatedAt, DateTime.utc(2026, 12, 26, 10));
      expect(first.updatedAt!.isUtc, isTrue);

      final second = await repo.vote(
        featureId: 'planned-google-sign-in',
        voterId: 'member-b',
        wantVoted: true,
      );
      expect(second.votes, 2);
      expect(second.voterIds, containsAll(['member-a', 'member-b']));

      final listed = await repo.listVotes();
      expect(listed, hasLength(1));
      final read = await repo.readVote('planned-google-sign-in');
      expect(read?.votes, 2);
      expect(read?.voterIds, containsAll(['member-a', 'member-b']));
      expect(await repo.readVote('missing-feature'), isNull);

      final down = await repo.vote(
        featureId: 'planned-google-sign-in',
        voterId: 'member-b',
        wantVoted: false,
      );
      expect(down.votes, 1);
      expect(down.voterIds, ['member-a']);

      final checksum = await repo.aggregateChecksum();
      expect(checksum.totalVotes, 1);
      expect(checksum.distinctVoters, 1);
      expect(checksum.latestUpdatedAt, DateTime.utc(2026, 12, 26, 10));
    });

    test('missing-row unvote returns a zero-vote record and creates no row', () async {
      final result = await repo.vote(
        featureId: 'missing-feature',
        voterId: 'tester',
        wantVoted: false,
      );
      expect(result.featureId, 'missing-feature');
      expect(result.votes, 0);
      expect(result.voterIds, isEmpty);
      expect(await repo.readVote('missing-feature'), isNull);
      expect(await repo.listVotes(), isEmpty);
    });

    test('a vote enqueues one ps_crud entry for table feature_votes', () async {
      await repo.vote(featureId: 'planned-native-store-apps', voterId: 'tester', wantVoted: true);
      final pending = await database.getNextCrudTransaction();
      expect(pending, isNotNull);
      expect(pending!.crud, isNotEmpty);
      expect(pending.crud.every((entry) => entry.table == 'feature_votes'), isTrue);
      expect(pending.crud.single.id, 'planned-native-store-apps');
      expect(pending.crud.single.op, UpdateType.put);
    });

    test('provider uses the synced repository when a database is injected', () async {
      final container = ProviderContainer(
        overrides: [
          backendModeProvider.overrideWithValue(BackendMode.powersync),
          featureVotesSyncDatabaseProvider.overrideWithValue(database),
        ],
      );
      addTearDown(container.dispose);
      final provided = container.read(featureVotesRepositoryProvider);
      expect(provided, isA<PowerSyncFeatureVotesRepository>());
      expect((provided as PowerSyncFeatureVotesRepository).usesLocalSyncStore, isTrue);
    });

    test('votes downloaded after the board opens appear without another vote', () async {
      final container = ProviderContainer(
        overrides: [
          featureVotingRepositoryProvider.overrideWithValue(InMemoryFeatureVotingRepository()),
          featureVotesRepositoryProvider.overrideWithValue(repo),
          featureVotesMemberIdProvider.overrideWithValue(() => 'tester'),
        ],
      );
      addTearDown(container.dispose);
      int shownVotes() => container
          .read(featureVotingProvider)
          .firstWhere((item) => item.id == 'planned-google-sign-in')
          .votes;
      container.listen(featureVotingProvider, (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(shownVotes(), 0);

      await database.execute(
        'INSERT INTO feature_votes (id, votes, voter_ids, updated_at) VALUES (?, ?, ?, ?)',
        ['planned-google-sign-in', 7, '[]', '2026-12-27T00:00:00.000Z'],
      );
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(shownVotes(), 7);
    });

    test('concurrent adds for the same feature keep both member votes', () async {
      final first = PowerSyncFeatureVotesRepository.synced(database: database);
      final second = PowerSyncFeatureVotesRepository.synced(database: database);
      await Future.wait([
        first.vote(featureId: 'planned-google-sign-in', voterId: 'member-a', wantVoted: true),
        second.vote(featureId: 'planned-google-sign-in', voterId: 'member-b', wantVoted: true),
      ]);
      final stored = await repo.readVote('planned-google-sign-in');
      expect(stored, isNotNull);
      expect(stored!.votes, 2);
      expect(stored.voterIds, containsAll(['member-a', 'member-b']));
    });
  });

  group('Gateway PowerSync connector', () {
    test('signed-out fetchCredentials returns null', () async {
      final connector = GatewayPowerSyncConnector(
        gatewayBaseUrl: _gateway,
        powerSyncUrl: _powerSyncUrl,
        getIdToken: () async => null,
        httpClient: MockClient((request) async => fail('signed-out must not call the gateway')),
      );
      expect(await connector.fetchCredentials(), isNull);
    });

    test('fetchCredentials posts the ID token and returns PowerSync credentials', () async {
      http.BaseRequest? captured;
      final connector = GatewayPowerSyncConnector(
        gatewayBaseUrl: _gateway,
        powerSyncUrl: _powerSyncUrl,
        getIdToken: () async => _idToken,
        httpClient: MockClient((request) async {
          captured = request;
          return http.Response(jsonEncode({'token': _syncJwt}), 200);
        }),
      );
      final credentials = await connector.fetchCredentials();
      expect(captured, isNotNull);
      expect(captured!.method, 'POST');
      expect(captured!.url, Uri.parse('$_gateway/api/auth/token'));
      expect(jsonDecode((captured! as http.Request).body), {'firebaseIdToken': _idToken});
      expect(credentials, isNotNull);
      expect(credentials!.endpoint, _powerSyncUrl);
      expect(credentials.token, _syncJwt);
    });

    test('non-200 token exchange throws without echoing the ID token', () async {
      final connector = GatewayPowerSyncConnector(
        gatewayBaseUrl: _gateway,
        powerSyncUrl: _powerSyncUrl,
        getIdToken: () async => _idToken,
        httpClient: MockClient((request) async => http.Response('denied $_idToken', 401)),
      );
      await expectLater(
        connector.fetchCredentials(),
        throwsA(
          isA<GatewayAuthException>().having(
            (error) => error.toString(),
            'message',
            allOf(isNot(contains(_idToken)), isNot(contains(_syncJwt))),
          ),
        ),
      );
    });

    test('uploadData posts queued feature_votes ops to /batch and completes', () async {
      final tempDir = await Directory.systemTemp.createTemp('feature-votes-upload-');
      final database = PowerSyncDatabase(
        schema: featureVotesSyncSchema,
        path: '${tempDir.path}/feature_votes.db',
      );
      await database.initialize();
      addTearDown(() async {
        await database.close();
        await tempDir.delete(recursive: true);
      });

      final repo = PowerSyncFeatureVotesRepository.synced(database: database);
      await repo.vote(featureId: 'planned-google-sign-in', voterId: 'tester', wantVoted: true);

      http.BaseRequest? batchRequest;
      final connector = GatewayPowerSyncConnector(
        gatewayBaseUrl: _gateway,
        powerSyncUrl: _powerSyncUrl,
        getIdToken: () async => _idToken,
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/api/auth/token')) {
            return http.Response(jsonEncode({'token': _syncJwt}), 200);
          }
          batchRequest = request;
          return http.Response('{"ok":true}', 200);
        }),
      );

      await connector.uploadData(database);
      expect(batchRequest, isNotNull);
      expect(batchRequest!.method, 'POST');
      expect(batchRequest!.url, Uri.parse('$_gateway/batch'));
      expect(batchRequest!.headers['authorization'], 'Bearer $_syncJwt');
      final body = jsonDecode((batchRequest! as http.Request).body) as Map<String, dynamic>;
      final crud = body['crud'] as List<dynamic>;
      expect(crud, isNotEmpty);
      final item = crud.first as Map<String, dynamic>;
      expect(item['table'], 'feature_votes');
      expect(item['id'], 'planned-google-sign-in');
      expect(item['op'], 'PUT');
      expect(await database.getNextCrudTransaction(), isNull);
      expect(connector.lastUploadConfirmed, isTrue);
      expect(connector.lastUploadFailure, isNull);
    });

    test('terminal 4xx batch refusal is not treated as confirmed delivery', () async {
      final tempDir = await Directory.systemTemp.createTemp('feature-votes-reject-');
      final database = PowerSyncDatabase(
        schema: featureVotesSyncSchema,
        path: '${tempDir.path}/feature_votes.db',
      );
      await database.initialize();
      addTearDown(() async {
        await database.close();
        await tempDir.delete(recursive: true);
      });

      final repo = PowerSyncFeatureVotesRepository.synced(database: database);
      await repo.vote(featureId: 'planned-google-sign-in', voterId: 'tester', wantVoted: true);

      final connector = GatewayPowerSyncConnector(
        gatewayBaseUrl: _gateway,
        powerSyncUrl: _powerSyncUrl,
        getIdToken: () async => _idToken,
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/api/auth/token')) {
            return http.Response(jsonEncode({'token': _syncJwt}), 200);
          }
          return http.Response('{"error":"rejected"}', 422);
        }),
      );

      await expectLater(
        connector.uploadData(database),
        throwsA(isA<GatewayUploadRejectedException>()),
      );
      expect(connector.lastUploadConfirmed, isFalse);
      expect(connector.lastUploadFailure, isNotNull);
      expect(connector.lastUploadFailure!.statusCode, 422);
      expect(connector.lastUploadFailure!.featureIds, ['planned-google-sign-in']);
    });

    test('a later timeout does not keep the previous upload confirmation', () async {
      final tempDir = await Directory.systemTemp.createTemp('feature-votes-timeout-');
      final database = PowerSyncDatabase(
        schema: featureVotesSyncSchema,
        path: '${tempDir.path}/feature_votes.db',
      );
      await database.initialize();
      addTearDown(() async {
        await database.close();
        await tempDir.delete(recursive: true);
      });

      final repo = PowerSyncFeatureVotesRepository.synced(database: database);
      var batchCalls = 0;
      final connector = GatewayPowerSyncConnector(
        gatewayBaseUrl: _gateway,
        powerSyncUrl: _powerSyncUrl,
        getIdToken: () async => _idToken,
        requestTimeout: const Duration(milliseconds: 40),
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/api/auth/token')) {
            return http.Response(jsonEncode({'token': _syncJwt}), 200);
          }
          batchCalls++;
          if (batchCalls == 1) return http.Response('{"ok":true}', 200);
          await Future<void>.delayed(const Duration(milliseconds: 200));
          return http.Response('{"ok":true}', 200);
        }),
      );

      await repo.vote(featureId: 'planned-google-sign-in', voterId: 'tester', wantVoted: true);
      await connector.uploadData(database);
      expect(connector.lastUploadConfirmed, isTrue);

      await repo.vote(featureId: 'planned-native-store-apps', voterId: 'tester', wantVoted: true);
      await expectLater(connector.uploadData(database), throwsA(isA<TimeoutException>()));
      expect(connector.lastUploadConfirmed, isFalse);
      final pending = await database.getNextCrudTransaction();
      expect(pending, isNotNull);
      expect(pending!.crud.single.table, 'feature_votes');
      expect(pending.crud.single.id, 'planned-native-store-apps');
    });

    test('a throwing rejection callback still completes the refused transaction', () async {
      final tempDir = await Directory.systemTemp.createTemp('feature-votes-callback-');
      final database = PowerSyncDatabase(
        schema: featureVotesSyncSchema,
        path: '${tempDir.path}/feature_votes.db',
      );
      await database.initialize();
      addTearDown(() async {
        await database.close();
        await tempDir.delete(recursive: true);
      });

      final repo = PowerSyncFeatureVotesRepository.synced(database: database);
      await repo.vote(featureId: 'planned-google-sign-in', voterId: 'tester', wantVoted: true);

      final connector = GatewayPowerSyncConnector(
        gatewayBaseUrl: _gateway,
        powerSyncUrl: _powerSyncUrl,
        getIdToken: () async => _idToken,
        onUploadRejected: (_) => throw StateError('callback failed'),
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/api/auth/token')) {
            return http.Response(jsonEncode({'token': _syncJwt}), 200);
          }
          return http.Response('{"error":"rejected"}', 422);
        }),
      );

      await expectLater(
        connector.uploadData(database),
        throwsA(isA<GatewayUploadRejectedException>()),
      );
      expect(await database.getNextCrudTransaction(), isNull);
      expect(connector.lastUploadConfirmed, isFalse);
      expect(connector.lastUploadFailure?.statusCode, 422);
    });

    test('confirmed delivery notifies recovery after a later success', () async {
      final tempDir = await Directory.systemTemp.createTemp('feature-votes-recover-');
      final database = PowerSyncDatabase(
        schema: featureVotesSyncSchema,
        path: '${tempDir.path}/feature_votes.db',
      );
      await database.initialize();
      addTearDown(() async {
        await database.close();
        await tempDir.delete(recursive: true);
      });

      final repo = PowerSyncFeatureVotesRepository.synced(database: database);
      var confirmed = 0;
      var refuseNext = true;
      final connector = GatewayPowerSyncConnector(
        gatewayBaseUrl: _gateway,
        powerSyncUrl: _powerSyncUrl,
        getIdToken: () async => _idToken,
        onUploadConfirmed: () => confirmed++,
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/api/auth/token')) {
            return http.Response(jsonEncode({'token': _syncJwt}), 200);
          }
          if (refuseNext) {
            refuseNext = false;
            return http.Response('{"error":"rejected"}', 422);
          }
          return http.Response('{"ok":true}', 200);
        }),
      );

      await repo.vote(featureId: 'planned-google-sign-in', voterId: 'tester', wantVoted: true);
      await expectLater(
        connector.uploadData(database),
        throwsA(isA<GatewayUploadRejectedException>()),
      );
      expect(connector.lastUploadFailure, isNotNull);
      expect(connector.lastUploadFailure!.statusCode, 422);
      expect(confirmed, 0);

      await repo.vote(featureId: 'planned-native-store-apps', voterId: 'tester', wantVoted: true);
      await connector.uploadData(database);
      expect(confirmed, 1);
      expect(connector.lastUploadConfirmed, isTrue);
      expect(connector.lastUploadFailure, isNull);
    });

    test('a throwing confirmation callback does not fail a completed upload', () async {
      final tempDir = await Directory.systemTemp.createTemp('feature-votes-confirm-callback-');
      final database = PowerSyncDatabase(
        schema: featureVotesSyncSchema,
        path: '${tempDir.path}/feature_votes.db',
      );
      await database.initialize();
      addTearDown(() async {
        await database.close();
        await tempDir.delete(recursive: true);
      });

      final repo = PowerSyncFeatureVotesRepository.synced(database: database);
      await repo.vote(featureId: 'planned-google-sign-in', voterId: 'tester', wantVoted: true);
      await repo.vote(featureId: 'planned-native-store-apps', voterId: 'tester', wantVoted: true);

      var batchCalls = 0;
      final connector = GatewayPowerSyncConnector(
        gatewayBaseUrl: _gateway,
        powerSyncUrl: _powerSyncUrl,
        getIdToken: () async => _idToken,
        onUploadConfirmed: () => throw StateError('callback failed'),
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/api/auth/token')) {
            return http.Response(jsonEncode({'token': _syncJwt}), 200);
          }
          batchCalls++;
          return http.Response('{"ok":true}', 200);
        }),
      );

      await connector.uploadData(database);
      expect(batchCalls, 2);
      expect(await database.getNextCrudTransaction(), isNull);
      expect(connector.lastUploadConfirmed, isTrue);
      expect(connector.lastUploadFailure, isNull);
    });

    test('plain HTTP gateway origins are refused before credentials are sent', () async {
      final connector = GatewayPowerSyncConnector(
        gatewayBaseUrl: 'http://gateway.example.test',
        powerSyncUrl: _powerSyncUrl,
        getIdToken: () async => _idToken,
        httpClient: MockClient(
          (request) async => fail('HTTP gateway must not receive credentials'),
        ),
      );

      await expectLater(
        connector.fetchCredentials(),
        throwsA(
          isA<GatewayAuthException>().having(
            (error) => error.toString(),
            'message',
            allOf(isNot(contains(_idToken)), contains('HTTPS')),
          ),
        ),
      );
    });
  });
}
