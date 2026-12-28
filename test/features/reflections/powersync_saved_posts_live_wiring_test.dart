import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:powersync/powersync.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/core/config/feature_votes_backend_mode.dart';
import 'package:refuge4serverpod/src/core/config/saved_posts_backend_mode.dart';
import 'package:refuge4serverpod/src/core/sync/gateway_powersync_connector.dart';
import 'package:refuge4serverpod/src/core/sync/saved_posts_sync_schema.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/powersync_saved_posts_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/saved_posts_providers.dart';
import 'package:refuge4serverpod/src/features/reflections/data/saved_posts_store.dart';
import 'package:refuge4serverpod/src/features/reflections/data/firestore_saved_posts_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/saved_posts_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _gateway = 'https://gateway.example.test';
const _powerSyncUrl = 'https://sync.example.test';
const _idToken = 'member-id-token-value';
const _syncJwt = 'eyJhbGciOiJub25lIn0.eyJleHAiOjE5OTk5OTk5OTl9.sig';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PowerSync Saved Posts fallback', () {
    test(
      'no database injected returns a PowerSyncSavedPostsRepository with usesLocalSyncStore false',
      () async {
        final container = ProviderContainer(
          overrides: [savedPostsBackendModeProvider.overrideWithValue(BackendMode.powersync)],
        );
        addTearDown(container.dispose);
        final repo = container.read(savedPostsRepositoryProvider);
        expect(repo, isA<PowerSyncSavedPostsRepository>());
        expect((repo as PowerSyncSavedPostsRepository).usesLocalSyncStore, isFalse);
        await repo.save(
          uid: 'member-a',
          postId: 'p1',
          data: {'content': 'hello', 'savedAt': '2026-12-26T10:00:00.000Z'},
        );
        final ids = await repo.readSavedIds('member-a');
        expect(ids, {'p1'});
        final snapshots = await repo.readSavedSnapshots('member-a');
        expect(snapshots, hasLength(1));
        expect(snapshots.first.data['content'], 'hello');
        expect(snapshots.first.data['isSaved'], true);
        expect(snapshots.first.savedAt, DateTime.utc(2026, 12, 26, 10));
      },
    );

    test('production flavor keeps Firestore even when PowerSync is requested', () {
      expect(
        resolveSavedPostsBackendMode(define: 'powersync', isProduction: true),
        BackendMode.firestore,
      );
      final container = ProviderContainer(
        overrides: [appFlavorProvider.overrideWithValue(AppFlavor.prod)],
      );
      addTearDown(container.dispose);
      expect(container.read(savedPostsBackendModeProvider), BackendMode.firestore);
      expect(container.read(savedPostsRepositoryProvider), isA<FirestoreSavedPostsRepository>());
    });
  });

  group('PowerSync Saved Posts local store', () {
    late Directory tempDir;
    late PowerSyncDatabase database;
    late PowerSyncSavedPostsRepository repo;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('saved-posts-sync-');
      database = PowerSyncDatabase(
        schema: refugeSyncSchemaFor(savedPostsUploadsEnabled: true),
        path: '${tempDir.path}/saved_posts.db',
      );
      await database.initialize();
      repo = PowerSyncSavedPostsRepository.synced(
        database: database,
        clock: () => DateTime.utc(2026, 12, 26, 10),
      );
    });

    tearDown(() async {
      resetSavedPostsRepositorySelection();
      await database.close();
      await tempDir.delete(recursive: true);
    });

    test('usesLocalSyncStore true and save/readSavedIds round-trip through SQLite', () async {
      expect(repo.usesLocalSyncStore, isTrue);
      await repo.save(
        uid: 'member-a',
        postId: 'p1',
        data: {'content': 'hello', 'savedAt': '2026-12-26T10:00:00.000Z'},
      );
      final ids = await repo.readSavedIds('member-a');
      expect(ids, {'p1'});
      final snapshots = await repo.readSavedSnapshots('member-a');
      expect(snapshots, hasLength(1));
      expect(snapshots.first.data['content'], 'hello');
      expect(snapshots.first.data['isSaved'], true);
      expect(snapshots.first.savedAt, DateTime.utc(2026, 12, 26, 10));
      final checksum = await repo.aggregateChecksum('member-a');
      expect(checksum.savedCount, 1);
      expect(checksum.distinctPosts, 1);
    });

    test('re-saving p1 with edited content merges the snapshot', () async {
      await repo.save(
        uid: 'member-a',
        postId: 'p1',
        data: {'content': 'hello', 'savedAt': '2026-12-26T10:00:00.000Z'},
      );
      await repo.save(
        uid: 'member-a',
        postId: 'p1',
        data: {'content': 'edited', 'savedAt': '2026-12-26T10:00:00.000Z'},
      );
      final snapshots = await repo.readSavedSnapshots('member-a');
      expect(snapshots, hasLength(1));
      expect(snapshots.first.data['content'], 'edited');
    });

    test('empty uid or empty postId save is a no-op', () async {
      await repo.save(
        uid: '',
        postId: 'p1',
        data: {'content': 'hello', 'savedAt': '2026-12-26T10:00:00.000Z'},
      );
      await repo.save(
        uid: 'member-a',
        postId: '',
        data: {'content': 'hello', 'savedAt': '2026-12-26T10:00:00.000Z'},
      );
      final ids = await repo.readSavedIds('member-a');
      expect(ids, isEmpty);
    });

    test('account scope: member-a saves p1, member-b readSavedIds is empty', () async {
      await repo.save(
        uid: 'member-a',
        postId: 'p1',
        data: {'content': 'hello', 'savedAt': '2026-12-26T10:00:00.000Z'},
      );
      final ids = await repo.readSavedIds('member-b');
      expect(ids, isEmpty);
    });

    test('account scope: member-b remove of p1 leaves member-a\'s p1', () async {
      await repo.save(
        uid: 'member-a',
        postId: 'p1',
        data: {'content': 'hello', 'savedAt': '2026-12-26T10:00:00.000Z'},
      );
      await repo.remove(uid: 'member-b', postId: 'p1');
      final ids = await repo.readSavedIds('member-a');
      expect(ids, {'p1'});
    });

    test('remove deletes only that member\'s row', () async {
      await repo.save(
        uid: 'member-a',
        postId: 'p1',
        data: {'content': 'hello', 'savedAt': '2026-12-26T10:00:00.000Z'},
      );
      await repo.remove(uid: 'member-a', postId: 'p1');
      final ids = await repo.readSavedIds('member-a');
      expect(ids, isEmpty);
    });

    test('a save enqueues a ps_crud entry with table belong_saved_posts', () async {
      await repo.save(
        uid: 'member-a',
        postId: 'p1',
        data: {'content': 'hello', 'savedAt': '2026-12-26T10:00:00.000Z'},
      );
      final pending = await database.getNextCrudTransaction();
      expect(pending, isNotNull);
      expect(pending!.crud, isNotEmpty);
      expect(pending.crud.every((entry) => entry.table == 'belong_saved_posts'), isTrue);
      expect(pending.crud.single.id, 'member-a|p1');
      expect(pending.crud.single.op, UpdateType.put);
    });

    test('provider uses the synced repository when a database is injected', () async {
      final container = ProviderContainer(
        overrides: [savedPostsBackendModeProvider.overrideWithValue(BackendMode.powersync)],
      );
      addTearDown(container.dispose);
      bindSavedPostsDatabase(database);
      final provided = container.read(savedPostsRepositoryProvider);
      expect(provided, isA<PowerSyncSavedPostsRepository>());
      expect((provided as PowerSyncSavedPostsRepository).usesLocalSyncStore, isTrue);
    });

    test('one bound database selects the same backend for the feed and providers', () {
      SavedPostsRepository provided(AppFlavor flavor) {
        final container = ProviderContainer(
          overrides: [appFlavorProvider.overrideWithValue(flavor)],
        );
        addTearDown(container.dispose);
        return container.read(savedPostsRepositoryProvider);
      }

      bindSavedPostsDatabase(database);
      expect(provided(AppFlavor.dev), same(resolveSavedPostsRepository(environment: 'dev')));
      expect(provided(AppFlavor.prod), isA<FirestoreSavedPostsRepository>());
      expect(
        resolveSavedPostsRepository(environment: 'prod'),
        isA<FirestoreSavedPostsRepository>(),
      );

      bindSavedPostsDatabase(database, backendMode: BackendMode.firestore);
      expect(provided(AppFlavor.dev), isA<FirestoreSavedPostsRepository>());
    });

    test('feed bookmarks reach SQLite with no provider read first', () async {
      SharedPreferences.setMockInitialValues({});
      bindSavedPostsDatabase(database, backendMode: BackendMode.powersync);

      final store = SavedPostsStore(customUserId: 'member-a', environment: 'dev');
      final feed = LocalPostRepository(savedPostsStore: store);
      final post = (await feed.getPosts(spaceKey: 'prayer')).first;
      await feed.toggleSavePost(postId: post.id);

      expect(await repo.readSavedIds('member-a'), contains(post.id));
      final pending = await database.getNextCrudTransaction();
      expect(pending!.crud.single.table, 'belong_saved_posts');
    });

    test('binding a database selects SQLite for the default feed store', () async {
      SharedPreferences.setMockInitialValues({});
      bindSavedPostsDatabase(database);

      final resolved = resolveSavedPostsRepository(environment: 'dev');
      expect(resolved, isA<PowerSyncSavedPostsRepository>());
      expect((resolved as PowerSyncSavedPostsRepository).usesLocalSyncStore, isTrue);

      final store = SavedPostsStore(customUserId: 'member-a', environment: 'dev');
      await store.persistToggle(
        postId: 'p1',
        isSaved: true,
        allSavedIds: {'p1'},
        savedPosts: const [],
      );
      expect(await repo.readSavedIds('member-a'), contains('p1'));
    });

    test('post IDs that differ only by whitespace stay separate', () async {
      const savedAt = '2026-12-26T10:00:00.000Z';
      await repo.save(uid: 'member-a', postId: 'p1', data: {'savedAt': savedAt});
      await repo.save(uid: 'member-a', postId: ' p1 ', data: {'savedAt': savedAt});
      expect(await repo.readSavedIds('member-a'), {'p1', ' p1 '});

      await repo.remove(uid: 'member-a', postId: ' p1 ');
      expect(await repo.readSavedIds('member-a'), {'p1'});
    });

    test('pipe characters in uid or postId keep snapshots on separate rows', () async {
      await repo.save(
        uid: 'member-a',
        postId: 'p1|p2',
        data: {'content': 'first-member-secret', 'savedAt': '2026-12-26T10:00:00.000Z'},
      );
      await repo.save(
        uid: 'member-a|p1',
        postId: 'p2',
        data: {'content': 'second-member', 'savedAt': '2026-12-26T10:00:00.000Z'},
      );

      final first = await repo.readSavedSnapshots('member-a');
      expect(first, hasLength(1));
      expect(first.single.postId, 'p1|p2');
      expect(first.single.data['content'], 'first-member-secret');

      final second = await repo.readSavedSnapshots('member-a|p1');
      expect(second, hasLength(1));
      expect(second.single.postId, 'p2');
      expect(second.single.data['content'], 'second-member');
    });
  });

  group('Gateway connector uploads saved posts', () {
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

    test('uploadData posts queued belong_saved_posts ops to /batch and completes', () async {
      final tempDir = await Directory.systemTemp.createTemp('saved-posts-upload-');
      addTearDown(() => tempDir.delete(recursive: true));
      final database = PowerSyncDatabase(
        schema: refugeSyncSchemaFor(savedPostsUploadsEnabled: true),
        path: '${tempDir.path}/saved_posts.db',
      );
      addTearDown(database.close);
      await database.initialize();

      final repo = PowerSyncSavedPostsRepository.synced(database: database);
      await repo.save(
        uid: 'member-a',
        postId: 'p1',
        data: {'content': 'hello', 'savedAt': '2026-12-26T10:00:00.000Z'},
      );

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
      expect(item['table'], 'belong_saved_posts');
      expect(item['id'], 'member-a|p1');
      expect(item['op'], 'PUT');
      expect(await database.getNextCrudTransaction(), isNull);
      expect(connector.lastUploadConfirmed, isTrue);
      expect(connector.lastUploadFailure, isNull);
    });

    test('without server support a bookmark stays local and votes still upload', () async {
      final tempDir = await Directory.systemTemp.createTemp('saved-posts-local-only-');
      addTearDown(() => tempDir.delete(recursive: true));
      final database = PowerSyncDatabase(
        schema: refugeSyncSchemaFor(),
        path: '${tempDir.path}/saved_posts.db',
      );
      addTearDown(database.close);
      await database.initialize();

      final repo = PowerSyncSavedPostsRepository.synced(database: database);
      await repo.save(
        uid: 'member-a',
        postId: 'p1',
        data: {'content': 'hello', 'savedAt': '2026-12-26T10:00:00.000Z'},
      );
      await database.execute(
        'INSERT INTO feature_votes (id, votes, voter_ids, updated_at) VALUES (?, ?, ?, ?)',
        ['feature-a', 1, '["member-a"]', '2026-12-26T10:00:00.000Z'],
      );

      final uploadedTables = <String>[];
      final connector = GatewayPowerSyncConnector(
        gatewayBaseUrl: _gateway,
        powerSyncUrl: _powerSyncUrl,
        getIdToken: () async => _idToken,
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/api/auth/token')) {
            return http.Response(jsonEncode({'token': _syncJwt}), 200);
          }
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final tables = [
            for (final item in body['crud'] as List<dynamic>)
              (item as Map<String, dynamic>)['table'] as String,
          ];
          uploadedTables.addAll(tables);
          final supported = tables.every((table) => table == 'feature_votes');
          return http.Response('{}', supported ? 200 : 422);
        }),
      );

      await connector.uploadData(database);

      expect(uploadedTables, ['feature_votes']);
      expect(await database.getNextCrudTransaction(), isNull);
      expect(await repo.readSavedIds('member-a'), {'p1'});
    });
  });
}
