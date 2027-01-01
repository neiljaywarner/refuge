import 'dart:convert';
import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:powersync/powersync.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/core/config/feature_votes_backend_mode.dart';
import 'package:refuge4serverpod/src/core/config/saved_posts_backend_mode.dart';
import 'package:refuge4serverpod/src/core/sync/feature_votes_sync_schema.dart';
import 'package:refuge4serverpod/src/core/sync/gateway_powersync_connector.dart';
import 'package:refuge4serverpod/src/core/sync/saved_posts_sync_schema.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/powersync_saved_posts_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/saved_posts_fallback_journal.dart';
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
    test('no database bound falls back to Firestore, not the in-memory store', () async {
      resetSavedPostsRepositorySelection();
      addTearDown(resetSavedPostsRepositorySelection);
      final container = ProviderContainer(
        overrides: [savedPostsBackendModeProvider.overrideWithValue(BackendMode.powersync)],
      );
      addTearDown(container.dispose);
      final repo = container.read(savedPostsRepositoryProvider);
      expect(repo, isA<FirestoreSavedPostsRepository>());
      expect(repo, isNot(isA<PowerSyncSavedPostsRepository>()));
      expect(resolveSavedPostsRepository(environment: 'dev'), isA<FirestoreSavedPostsRepository>());
    });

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

    test('default schema gates belong_saved_posts uploads off until gateway /batch supports it (#1259)', () {
      final defaultTable = refugeSyncSchemaFor().tables.firstWhere(
        (table) => table.name == 'belong_saved_posts',
      );
      expect(defaultTable.localOnly, isTrue);

      final uploadsEnabledTable = refugeSyncSchemaFor(savedPostsUploadsEnabled: true).tables
          .firstWhere((table) => table.name == 'belong_saved_posts');
      expect(uploadsEnabledTable.localOnly, isFalse);
    });

    test('without server support a bookmark stays local and votes still upload', () async {
      final tempDir = await Directory.systemTemp.createTemp('saved-posts-local-only-');
      addTearDown(() => tempDir.delete(recursive: true));
      final database = PowerSyncDatabase(
        schema: refugeSyncSchemaFor(savedPostsUploadsEnabled: false),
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

  group('PowerSync fallback replay journal reconciliation (#1212)', () {
    late Directory tempDir;
    late String dbPath;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      resetSavedPostsRepositorySelection();
      tempDir = await Directory.systemTemp.createTemp('saved-posts-reconcile-');
      dbPath = '${tempDir.path}/saved_posts_reconcile.db';
    });

    tearDown(() async {
      resetSavedPostsRepositorySelection();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    Future<PowerSyncDatabase> openDatabase({bool uploadsEnabled = true}) async {
      final db = PowerSyncDatabase(
        schema: refugeSyncSchemaFor(savedPostsUploadsEnabled: uploadsEnabled),
        path: dbPath,
      );
      await db.initialize();
      return db;
    }

    test('removal during unbound fallback does not resurrect when SQLite is bound again', () async {
      // Session 1: SQLite is bound and member-a saves post-1.
      final db1 = await openDatabase();
      bindSavedPostsDatabase(db1);
      final store1 = SavedPostsStore(customUserId: 'member-a', environment: 'dev');
      await store1.persistToggle(
        postId: 'post-1',
        isSaved: true,
        allSavedIds: {'post-1'},
        savedPosts: const [],
      );
      expect(await store1.readSavedIds(), {'post-1'});
      // Drain initial PUT so we can verify the later reconciled DELETE queues cleanly.
      while (true) {
        final tx = await db1.getNextCrudTransaction();
        if (tx == null) break;
        await tx.complete();
      }
      await db1.close();

      // Session 2: startup bootstrap failed (no DB bound), PowerSync mode falls back to Firestore.
      resetSavedPostsRepositorySelection();
      setSavedPostsBackendModeForTesting(.powersync);
      expect(resolveSavedPostsRepository(environment: 'dev'), isA<FirestoreSavedPostsRepository>());
      final store2 = SavedPostsStore(customUserId: 'member-a', environment: 'dev');
      await store2.persistToggle(
        postId: 'post-1',
        isSaved: false,
        allSavedIds: const {},
        savedPosts: const [],
      );
      expect(await store2.readSavedIds(), isEmpty);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(savedPostsFallbackJournalKey('member-a')), isNotNull);

      // Session 3: SQLite is bound again; reconciliation removes the stale SQLite row first.
      final db3 = await openDatabase();
      addTearDown(db3.close);
      bindSavedPostsDatabase(db3);
      final store3 = SavedPostsStore(customUserId: 'member-a', environment: 'dev');
      expect(await store3.readSavedIds(), isEmpty);
      expect(await store3.readSavedPostSnapshots(), isEmpty);
      expect(prefs.getString(savedPostsFallbackJournalKey('member-a')), isNull);

      final pending = await db3.getNextCrudTransaction();
      expect(pending, isNotNull);
      expect(pending!.crud.single.table, 'belong_saved_posts');
      expect(pending.crud.single.op, UpdateType.delete);
      expect(pending.crud.single.id, 'member-a|post-1');
    });

    test('fallback save and remove-then-resave reconcile to latest state per account', () async {
      final db1 = await openDatabase();
      bindSavedPostsDatabase(db1);
      final repo1 = resolveSavedPostsRepository(environment: 'dev');
      await repo1.save(
        uid: 'member-a',
        postId: 'post-1',
        data: const {'content': 'old', 'savedAt': '2026-12-26T10:00:00.000Z'},
      );
      await repo1.save(
        uid: 'member-b',
        postId: 'post-1',
        data: const {'content': 'member-b-keep', 'savedAt': '2026-12-26T10:00:00.000Z'},
      );
      await db1.close();

      // Unbound fallback: member-a removes then re-saves post-1, and adds post-2.
      resetSavedPostsRepositorySelection();
      setSavedPostsBackendModeForTesting(.powersync);
      final fallback = resolveSavedPostsRepository(environment: 'dev');
      await fallback.remove(uid: 'member-a', postId: 'post-1');
      await fallback.save(
        uid: 'member-a',
        postId: 'post-1',
        data: const {'content': 'resaved', 'savedAt': '2026-12-27T10:00:00.000Z'},
      );
      await fallback.save(
        uid: 'member-a',
        postId: 'post-2',
        data: const {'content': 'added-in-fallback', 'savedAt': '2026-12-27T11:00:00.000Z'},
      );

      // Rebind SQLite: member-a gets latest reconciled state; member-b is untouched.
      final db2 = await openDatabase();
      addTearDown(db2.close);
      bindSavedPostsDatabase(db2);
      final rebound = resolveSavedPostsRepository(environment: 'dev');

      expect(await rebound.readSavedIds('member-a'), {'post-1', 'post-2'});
      final snapshotsA = {
        for (final s in await rebound.readSavedSnapshots('member-a')) s.postId: s,
      };
      expect(snapshotsA['post-1']?.data['content'], 'resaved');
      expect(snapshotsA['post-2']?.data['content'], 'added-in-fallback');

      expect(await rebound.readSavedIds('member-b'), {'post-1'});
      final snapshotsB = await rebound.readSavedSnapshots('member-b');
      expect(snapshotsB.single.data['content'], 'member-b-keep');
    });

    test('production and explicit Firestore mode do not record fallback journal entries', () async {
      resetSavedPostsRepositorySelection();
      setSavedPostsBackendModeForTesting(.powersync);
      final prodRepo = resolveSavedPostsRepository(environment: 'prod');
      await prodRepo.remove(uid: 'member-a', postId: 'post-1');

      setSavedPostsBackendModeForTesting(.firestore);
      final firestoreDevRepo = resolveSavedPostsRepository(environment: 'dev');
      await firestoreDevRepo.remove(uid: 'member-a', postId: 'post-1');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(savedPostsFallbackJournalKey('member-a')), isNull);
    });

    test(
      'ownership-rejected save and remove persist in fallback journal and replay on claim',
      () async {
        final db = PowerSyncDatabase(
          schema: Schema([
            ...refugeSyncSchemaFor(savedPostsUploadsEnabled: true).tables,
            syncOwnerTable,
          ]),
          path: dbPath,
        );
        addTearDown(db.close);
        await db.initialize();

        Future<void> setOwner(String uid) async {
          await db.execute('DELETE FROM sync_owner');
          await db.execute('INSERT INTO sync_owner (id, uid) VALUES (?, ?)', ['owner', uid]);
        }

        // Member A currently owns sync_owner (simulating the brief auth-switch window).
        await setOwner('member-a');
        final journal = SavedPostsFallbackJournal();
        final repo = PowerSyncSavedPostsRepository.synced(
          database: db,
          fallbackJournal: journal,
          clock: () => DateTime.utc(2026, 12, 27, 12),
        );

        // Member B saves post-1 while member A still owns sync_owner.
        await repo.save(
          uid: 'member-b',
          postId: 'post-1',
          data: const {'content': 'queued during switch'},
        );
        // Nothing enters member A's SQLite queue, yet member B reads the saved post immediately.
        expect(await db.getNextCrudTransaction(), isNull);
        expect(await repo.readSavedIds('member-b'), {'post-1'});
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(savedPostsFallbackJournalKey('member-b')), isNotNull);

        // Once member B claims sync_owner, the journaled save replays into SQLite & ps_crud.
        await setOwner('member-b');
        expect(await repo.readSavedIds('member-b'), {'post-1'});
        expect(prefs.getString(savedPostsFallbackJournalKey('member-b')), isNull);
        final putTx = await db.getNextCrudTransaction();
        expect(putTx, isNotNull);
        expect(putTx!.crud.single.id, 'member-b|post-1');
        expect(putTx.crud.single.op, UpdateType.put);
        await putTx.complete();

        // Member A temporarily owns sync_owner again while member B removes post-1.
        await setOwner('member-a');
        await repo.remove(uid: 'member-b', postId: 'post-1');
        expect(await db.getNextCrudTransaction(), isNull);
        expect(await repo.readSavedIds('member-b'), isEmpty);

        // Once member B owns sync_owner again, the removal replays and enqueues DELETE.
        await setOwner('member-b');
        expect(await repo.readSavedIds('member-b'), isEmpty);
        expect(prefs.getString(savedPostsFallbackJournalKey('member-b')), isNull);
        final deleteTx = await db.getNextCrudTransaction();
        expect(deleteTx, isNotNull);
        expect(deleteTx!.crud.single.id, 'member-b|post-1');
        expect(deleteTx.crud.single.op, UpdateType.delete);
      },
    );

    test(
      'ownership-rejected save and remove throw StateError when no fallback journal exists',
      () async {
        final db = PowerSyncDatabase(
          schema: Schema([
            ...refugeSyncSchemaFor(savedPostsUploadsEnabled: true).tables,
            syncOwnerTable,
          ]),
          path: dbPath,
        );
        addTearDown(db.close);
        await db.initialize();
        await db.execute('INSERT INTO sync_owner (id, uid) VALUES (?, ?)', ['owner', 'member-a']);

        final repo = PowerSyncSavedPostsRepository.synced(database: db);
        await expectLater(
          repo.save(uid: 'member-b', postId: 'post-1', data: const {'content': 'blocked'}),
          throwsStateError,
        );
        await expectLater(repo.remove(uid: 'member-b', postId: 'post-1'), throwsStateError);
        expect(await db.getNextCrudTransaction(), isNull);
      },
    );

    test('remove clears stale pending journal save when ownership flips before delete', () async {
      final db = PowerSyncDatabase(
        schema: Schema([
          ...refugeSyncSchemaFor(savedPostsUploadsEnabled: true).tables,
          syncOwnerTable,
        ]),
        path: dbPath,
      );
      addTearDown(db.close);
      await db.initialize();

      // Seed an existing row for member-b, then hand sync_owner to member-a.
      await db.execute('INSERT INTO sync_owner (id, uid) VALUES (?, ?)', ['owner', 'member-b']);
      final journal = SavedPostsFallbackJournal();
      final repo = PowerSyncSavedPostsRepository.synced(database: db, fallbackJournal: journal);
      await repo.save(
        uid: 'member-b',
        postId: 'post-1',
        data: const {'content': 'initial', 'savedAt': '2026-12-26T10:00:00.000Z'},
      );
      await db.execute('DELETE FROM sync_owner');
      await db.execute('INSERT INTO sync_owner (id, uid) VALUES (?, ?)', ['owner', 'member-a']);
      await journal.recordSave(
        uid: 'member-b',
        postId: 'post-1',
        data: const {'content': 'stale-journal-save', 'savedAt': '2026-12-27T10:00:00.000Z'},
      );

      // Flip sync_owner to member-b between the reconcile callback and the delete.
      await journal.applyMutation(
        uid: 'member-b',
        postId: 'post-1',
        fallbackEntry: const SavedPostsFallbackEntry(isSave: false),
        onReconcileSave: (_, _) async {
          await db.execute('DELETE FROM sync_owner');
          await db.execute('INSERT INTO sync_owner (id, uid) VALUES (?, ?)', ['owner', 'member-b']);
          return false;
        },
        onReconcileRemove: (_, _) async => false,
        apply: () async {
          await db.execute('DELETE FROM belong_saved_posts WHERE user_id = ? AND post_id = ?', [
            'member-b',
            'post-1',
          ]);
          return true;
        },
      );

      // The stale pending save was cleared and cannot resurrect post-1 on read.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(savedPostsFallbackJournalKey('member-b')), isNull);
      expect(await repo.readSavedIds('member-b'), isEmpty);
    });

    test('pending removal stays in journal until downloaded server row is deleted or post-mutation checkpoint completes', () async {
      final db = await openDatabase();
      addTearDown(db.close);
      final t0 = DateTime.utc(2026, 12, 27, 10);
      final t1 = DateTime.utc(2026, 12, 27, 11);
      final t2 = DateTime.utc(2026, 12, 27, 12);
      var now = t1;
      final journal = SavedPostsFallbackJournal(clock: () => now);
      await journal.recordRemove(uid: 'member-a', postId: 'post-1');

      // A past full sync at T0 (before removal at T1) must NOT drop the removal.
      DateTime? lastSyncedAt = t0;
      final repo = PowerSyncSavedPostsRepository.synced(
        database: db,
        fallbackJournal: journal,
        fullSyncLastSyncedAt: () => lastSyncedAt,
        clock: () => now,
      );

      expect(await repo.readSavedIds('member-a'), isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(savedPostsFallbackJournalKey('member-a')), isNotNull);
      expect(await db.getNextCrudTransaction(), isNull);

      // Simulate PowerSync downloading the server row directly into ps_data__belong_saved_posts.
      await db.execute('INSERT INTO ps_data__belong_saved_posts (id, data) VALUES (?, ?)', [
        'member-a|post-1',
        jsonEncode({
          'user_id': 'member-a',
          'post_id': 'post-1',
          'data': jsonEncode({'id': 'post-1', 'content': 'from-server', 'isSaved': true}),
          'saved_at': '2026-12-26T10:00:00.000Z',
        }),
      ]);

      // Next read reconciles against the downloaded row, queues DELETE, and clears the journal.
      expect(await repo.readSavedIds('member-a'), isEmpty);
      expect(prefs.getString(savedPostsFallbackJournalKey('member-a')), isNull);
      final deleteTx = await db.getNextCrudTransaction();
      expect(deleteTx, isNotNull);
      expect(deleteTx!.crud.single.table, 'belong_saved_posts');
      expect(deleteTx.crud.single.id, 'member-a|post-1');
      expect(deleteTx.crud.single.op, UpdateType.delete);

      // Removing an already-absent post stays pending while lastSyncedAt <= T1,
      // and clears only after a checkpoint completes at T2 > T1.
      await journal.recordRemove(uid: 'member-a', postId: 'already-gone');
      expect(await repo.readSavedIds('member-a'), isEmpty);
      expect(prefs.getString(savedPostsFallbackJournalKey('member-a')), isNotNull);

      lastSyncedAt = t2;
      expect(await repo.readSavedIds('member-a'), isEmpty);
      expect(prefs.getString(savedPostsFallbackJournalKey('member-a')), isNull);
    });

    test('fullSyncLastSyncedAtFromStatusJson parses priority_status timestamp and ignores bare has_synced', () {
      final fullPriority = StreamPriority.fullSyncPriority.priorityNumber;
      final expected = DateTime.utc(2026, 12, 27, 12, 30);
      expect(
        fullSyncLastSyncedAtFromStatusJson(
          jsonEncode({
            'connected': false,
            'connecting': false,
            'priority_status': [
              {
                'priority': 0,
                'has_synced': true,
                'last_synced_at': expected.microsecondsSinceEpoch,
              },
              {'priority': fullPriority, 'has_synced': true, 'last_synced_at': null},
            ],
          }),
        ),
        isNull,
      );
      expect(
        fullSyncLastSyncedAtFromStatusJson(
          jsonEncode({
            'connected': false,
            'connecting': false,
            'priority_status': [
              {
                'priority': fullPriority,
                'has_synced': true,
                'last_synced_at': expected.microsecondsSinceEpoch,
              },
            ],
          }),
        ),
        expected,
      );
      expect(
        fullSyncLastSyncedAtFromStatusJson(
          jsonEncode({'has_synced': true, 'last_synced_at': expected.microsecondsSinceEpoch}),
        ),
        isNull,
      );
    });

    test('real powersync_offline_sync_status() SQL helper keeps removal until post-mutation checkpoint completes', () async {
      final db = await openDatabase();
      addTearDown(db.close);
      final t0 = DateTime.utc(2026, 12, 27, 10);
      final t1 = DateTime.utc(2026, 12, 27, 11);
      final t2 = DateTime.utc(2026, 12, 27, 12);
      final journal = SavedPostsFallbackJournal(clock: () => t1);

      // No fullSyncLastSyncedAt override: goes through SELECT powersync_offline_sync_status().
      final repo = PowerSyncSavedPostsRepository.synced(
        database: db,
        fallbackJournal: journal,
        clock: () => t1,
      );
      final prefs = await SharedPreferences.getInstance();

      // 1. A past full-sync checkpoint at T0 (before removal at T1) reports
      //    has_synced = true, yet removal recorded at T1 MUST stay pending.
      await db.execute('INSERT INTO ps_sync_state (priority, last_synced_at) VALUES (?, ?)', [
        StreamPriority.fullSyncPriority.priorityNumber,
        t0.microsecondsSinceEpoch,
      ]);
      final statusBefore = await db.getOptional('SELECT powersync_offline_sync_status() AS r');
      final parsedT0 = fullSyncLastSyncedAtFromStatusJson(statusBefore!['r']! as String);
      expect(parsedT0, t0);

      await journal.recordRemove(uid: 'member-a', postId: 'absent-until-t2');
      expect(await repo.readSavedIds('member-a'), isEmpty);
      expect(prefs.getString(savedPostsFallbackJournalKey('member-a')), isNotNull);

      // 2. Once a full-sync checkpoint completes at T2 > T1, the absent removal clears.
      await db.execute('DELETE FROM ps_sync_state');
      await db.execute('INSERT INTO ps_sync_state (priority, last_synced_at) VALUES (?, ?)', [
        StreamPriority.fullSyncPriority.priorityNumber,
        t2.microsecondsSinceEpoch,
      ]);
      final statusAfter = await db.getOptional('SELECT powersync_offline_sync_status() AS r');
      final parsedT2 = fullSyncLastSyncedAtFromStatusJson(statusAfter!['r']! as String);
      expect(parsedT2, t2);

      expect(await repo.readSavedIds('member-a'), isEmpty);
      expect(prefs.getString(savedPostsFallbackJournalKey('member-a')), isNull);

      // 3. powersync_clear(0) resets sync state -> subsequent absent removal defers again.
      await db.writeTransaction((tx) => tx.execute('SELECT powersync_clear(0)'));
      await journal.recordRemove(uid: 'member-a', postId: 'absent-after-clear');
      expect(await repo.readSavedIds('member-a'), isEmpty);
      expect(prefs.getString(savedPostsFallbackJournalKey('member-a')), isNotNull);
    });

    test(
      'journal reloads SharedPreferences before reading/replaying so another tab writes are seen',
      () async {
        final sharedStore = <String, Object>{};
        final tabAPrefs = _FakeTabSharedPreferences(sharedStore);
        final tabBPrefs = _FakeTabSharedPreferences(sharedStore);

        final journalA = SavedPostsFallbackJournal(prefsProvider: () async => tabAPrefs);
        final journalB = SavedPostsFallbackJournal(prefsProvider: () async => tabBPrefs);

        // Tab A primes its cache with post-1, then Tab B writes post-2 to shared backing storage.
        await journalA.recordSave(
          uid: 'member-a',
          postId: 'post-1',
          data: const {'content': 'from-tab-a'},
        );
        await journalB.recordSave(
          uid: 'member-a',
          postId: 'post-2',
          data: const {'content': 'from-tab-b'},
        );
        // Tab A's stale cache does not yet know about post-2 until reload() is called.
        expect(
          tabAPrefs.getString(savedPostsFallbackJournalKey('member-a')),
          isNot(contains('post-2')),
        );

        final replayed = <String>[];
        final reloadsBefore = tabAPrefs.reloadCount;
        await journalA.reconcile(
          uid: 'member-a',
          onSave: (postId, _) async {
            replayed.add(postId);
            return true;
          },
          onRemove: (_, _) async => true,
        );

        expect(tabAPrefs.reloadCount, greaterThan(reloadsBefore));
        expect(replayed.toSet(), {'post-1', 'post-2'});
        expect(sharedStore[savedPostsFallbackJournalKey('member-a')], isNull);
      },
    );

    test('journal propagates StateError and keeps pending state when setString or remove returns false', () async {
      final sharedStore = <String, Object>{};
      final prefs = _FakeTabSharedPreferences(sharedStore);
      final journal = SavedPostsFallbackJournal(prefsProvider: () async => prefs);

      await journal.recordSave(
        uid: 'member-a',
        postId: 'post-1',
        data: const {'content': 'existing'},
      );
      final snapshotBeforeFailure = sharedStore[savedPostsFallbackJournalKey('member-a')];

      // recordSave / recordRemove propagate failure when setString returns false.
      prefs.failSetString = true;
      await expectLater(
        journal.recordSave(uid: 'member-a', postId: 'post-2', data: const {'content': 'drop?'}),
        throwsStateError,
      );
      await expectLater(journal.recordRemove(uid: 'member-a', postId: 'post-2'), throwsStateError);
      expect(sharedStore[savedPostsFallbackJournalKey('member-a')], snapshotBeforeFailure);

      // reconcile propagates failure when remove returns false and preserves pending state.
      prefs.failSetString = false;
      prefs.failRemove = true;
      await expectLater(
        journal.reconcile(
          uid: 'member-a',
          onSave: (_, _) async => true,
          onRemove: (_, _) async => true,
        ),
        throwsStateError,
      );
      expect(sharedStore[savedPostsFallbackJournalKey('member-a')], snapshotBeforeFailure);

      // applyMutation propagates failure when persisting a rejected write fails.
      prefs.failRemove = false;
      prefs.failSetString = true;
      final db = PowerSyncDatabase(
        schema: Schema([
          ...refugeSyncSchemaFor(savedPostsUploadsEnabled: true).tables,
          syncOwnerTable,
        ]),
        path: dbPath,
      );
      addTearDown(db.close);
      await db.initialize();
      await db.execute('INSERT INTO sync_owner (id, uid) VALUES (?, ?)', ['owner', 'member-other']);
      final repo = PowerSyncSavedPostsRepository.synced(database: db, fallbackJournal: journal);

      await expectLater(
        repo.save(uid: 'member-a', postId: 'post-3', data: const {'content': 'unwritable'}),
        throwsStateError,
      );
      await expectLater(repo.remove(uid: 'member-a', postId: 'post-3'), throwsStateError);
      // Existing recoverable pending entry for post-1 was never lost.
      expect(sharedStore[savedPostsFallbackJournalKey('member-a')], snapshotBeforeFailure);
    });

    test(
      'applyMutation rejects with StateError before applying when SharedPreferences is unavailable',
      () async {
        final db = await openDatabase();
        addTearDown(db.close);
        final unavailableJournal = SavedPostsFallbackJournal(prefsProvider: () async => null);
        var applyCalled = false;
        await expectLater(
          unavailableJournal.applyMutation(
            uid: 'member-a',
            postId: 'post-1',
            fallbackEntry: const SavedPostsFallbackEntry(isSave: true),
            onReconcileSave: (_, _) async => true,
            onReconcileRemove: (_, _) async => true,
            apply: () async {
              applyCalled = true;
              return true;
            },
          ),
          throwsStateError,
        );
        expect(applyCalled, isFalse);

        // Repository save/remove with unavailable preferences reject before touching SQLite.
        final repo = PowerSyncSavedPostsRepository.synced(
          database: db,
          fallbackJournal: unavailableJournal,
        );
        await expectLater(
          repo.save(uid: 'member-a', postId: 'post-1', data: const {'content': 'blocked'}),
          throwsStateError,
        );
        await expectLater(repo.remove(uid: 'member-a', postId: 'post-1'), throwsStateError);
        expect(await db.getNextCrudTransaction(), isNull);
      },
    );

    test(
      'reconcile and applyMutation merge cross-tab writes right before persisting without drops',
      () async {
        final sharedStore = <String, Object>{};
        final tabAPrefs = _FakeTabSharedPreferences(sharedStore);
        final tabBPrefs = _FakeTabSharedPreferences(sharedStore);
        final journalA = SavedPostsFallbackJournal(prefsProvider: () async => tabAPrefs);
        final journalB = SavedPostsFallbackJournal(prefsProvider: () async => tabBPrefs);

        // 1. Concurrent cross-tab writes during reconcile:
        //    Tab A reconciles post-1 (remove) and post-2 (remove).
        //    Mid-reconcile, Tab B adds post-3 (save) AND supersedes post-2 with a newer save.
        await journalA.recordRemove(uid: 'member-a', postId: 'post-1');
        await journalA.recordRemove(uid: 'member-a', postId: 'post-2');

        final remainingAfterReconcile = await journalA.reconcile(
          uid: 'member-a',
          onSave: (_, _) async => true,
          onRemove: (postId, _) async {
            if (postId == 'post-1') {
              await journalB.recordSave(
                uid: 'member-a',
                postId: 'post-3',
                data: const {'content': 'tab-b-added'},
              );
              await journalB.recordSave(
                uid: 'member-a',
                postId: 'post-2',
                data: const {'content': 'tab-b-supersedes-remove'},
              );
            }
            return true;
          },
        );

        // post-1 (unchanged revision) was cleared; post-3 and Tab B's newer post-2 survived!
        expect(remainingAfterReconcile.keys.toSet(), {'post-2', 'post-3'});
        expect(remainingAfterReconcile['post-2']?.isSave, isTrue);
        expect(remainingAfterReconcile['post-2']?.data?['content'], 'tab-b-supersedes-remove');
        expect(remainingAfterReconcile['post-3']?.data?['content'], 'tab-b-added');

        // 2. Concurrent cross-tab write during applyMutation (when apply returns false):
        await journalA.applyMutation(
          uid: 'member-a',
          postId: 'post-4',
          fallbackEntry: const SavedPostsFallbackEntry(isSave: false),
          onReconcileSave: (_, _) async => false,
          onReconcileRemove: (_, _) async => false,
          apply: () async {
            await journalB.recordSave(
              uid: 'member-a',
              postId: 'post-5',
              data: const {'content': 'tab-b-during-apply'},
            );
            return false;
          },
        );

        final finalReplayed = <String, bool>{};
        await journalB.reconcile(
          uid: 'member-a',
          onSave: (postId, _) async {
            finalReplayed[postId] = true;
            return true;
          },
          onRemove: (postId, _) async {
            finalReplayed[postId] = false;
            return true;
          },
        );
        expect(finalReplayed, {'post-2': true, 'post-3': true, 'post-4': false, 'post-5': true});
        expect(sharedStore[savedPostsFallbackJournalKey('member-a')], isNull);
      },
    );

    test(
      'lockless fallback recovers when another tab overwrites the journal key concurrently',
      () async {
        final sharedStore = <String, Object>{};
        var clobberedOnce = false;
        final tabAPrefs = _FakeTabSharedPreferences(
          sharedStore,
          onAfterSetString: (key) {
            if (clobberedOnce) return;
            clobberedOnce = true;
            // Simulate Tab B overwriting the key from a stale snapshot right after Tab A wrote.
            sharedStore[key] = jsonEncode({
              'post-from-tab-b': {
                'op': 'save',
                'data': {'content': 'tab-b'},
                'rev': 'rev-tab-b',
              },
            });
          },
        );
        final journalA = SavedPostsFallbackJournal(
          prefsProvider: () async => tabAPrefs,
          assumeNativeCrossTabLock: false,
        );

        await journalA.recordSave(
          uid: 'member-a',
          postId: 'post-from-tab-a',
          data: const {'content': 'tab-a'},
        );

        final persisted = jsonDecode(
          sharedStore[savedPostsFallbackJournalKey('member-a')]! as String,
        ) as Map<String, dynamic>;
        expect(persisted.keys.toSet(), {'post-from-tab-a', 'post-from-tab-b'});
      },
    );

    test('unbound fallback normalizes savedAt once and passes the identical map to Firestore and journal', () async {
      final fakeFirestore = FakeFirebaseFirestore();
      final sharedStore = <String, Object>{};
      final prefs = _FakeTabSharedPreferences(sharedStore);
      var tick = 0;
      DateTime advancingClock() => DateTime.utc(2026, 12, 27, 15, 0, ++tick);

      final journal = SavedPostsFallbackJournal(
        prefsProvider: () async => prefs,
        clock: advancingClock,
      );
      final fallbackRepo = createFallbackFirestoreSavedPostsRepositoryForTesting(
        journal: journal,
        customFirestore: fakeFirestore,
        clock: advancingClock,
      );

      // Save without savedAt: clock advances on every call, so Firestore and
      // journal match only if savedAt was normalized once before both writes.
      await fallbackRepo.save(
        uid: 'member-a',
        postId: 'post-norm',
        data: const {'content': 'normalized once'},
      );

      final doc = await fakeFirestore
          .collection('users')
          .doc('member-a')
          .collection('saved_posts')
          .doc('post-norm')
          .get();
      final firestoreSavedAt = doc.data()!['savedAt'] as String;

      final journalDecoded = jsonDecode(
        sharedStore[savedPostsFallbackJournalKey('member-a')]! as String,
      ) as Map<String, dynamic>;
      final journalEntry = journalDecoded['post-norm'] as Map<String, dynamic>;
      final journalData = journalEntry['data'] as Map<String, dynamic>;
      expect(journalData['savedAt'], firestoreSavedAt);
      expect(journalData['id'], 'post-norm');
      expect(journalData['isSaved'], true);
    });
  });
}

class _FakeTabSharedPreferences extends Fake implements SharedPreferences {
  _FakeTabSharedPreferences(this._backingStore, {this.onAfterSetString})
    : _cache = Map<String, Object>.from(_backingStore);

  final Map<String, Object> _backingStore;
  final Map<String, Object> _cache;
  final void Function(String key)? onAfterSetString;

  int reloadCount = 0;
  bool failSetString = false;
  bool failRemove = false;

  @override
  String? getString(String key) => _cache[key] as String?;

  @override
  Future<bool> setString(String key, String value) async {
    if (failSetString) return false;
    _backingStore[key] = value;
    _cache[key] = value;
    onAfterSetString?.call(key);
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    if (failRemove) return false;
    _backingStore.remove(key);
    _cache.remove(key);
    return true;
  }

  @override
  Future<void> reload() async {
    reloadCount++;
    _cache
      ..clear()
      ..addAll(_backingStore);
  }
}
