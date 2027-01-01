import 'dart:convert';
import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:powersync/powersync.dart';
import 'package:refuge4serverpod/src/core/sync/gateway_powersync_connector.dart';
import 'package:refuge4serverpod/src/core/sync/saved_posts_sync_schema.dart';
import 'package:refuge4serverpod/src/features/reflections/data/firestore_saved_posts_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/powersync_saved_posts_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/saved_posts_providers.dart';
import 'package:refuge4serverpod/src/features/reflections/data/saved_posts_store.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/post.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/saved_posts_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _uid = 'parity-member-1259';
const _gateway = 'https://gateway.example.test';
const _powerSyncUrl = 'https://sync.example.test';
const _syncJwt = 'eyJhbGciOiJub25lIn0.eyJleHAiOjE5OTk5OTk5OTl9.sig';
const _expectedPostAContent = 'Quiet evening reflection saved for later.';

Post _samplePost(String id, String content) => Post(
  id: id,
  authorName: 'Fellow Member',
  spaceKey: 'prayer',
  toneTag: '[Comfort Only]',
  content: content,
  timestamp: DateTime.utc(2026, 12, 20, 9),
  reactions: const {'peace': 1},
);

/// Runs the full save -> hard reload -> unsave -> hard reload lifecycle against
/// a single backend harness and returns checkpoints for cross-backend parity.
class _BackendHarness {
  _BackendHarness({
    required this.label,
    required this.openRepository,
    required this.simulateHardReload,
  });

  final String label;
  final Future<SavedPostsRepository> Function() openRepository;
  final Future<void> Function() simulateHardReload;
}

typedef _LifecycleCheckpoints = ({
  Set<String> idsAfterSave,
  Set<String> idsAfterSaveReload,
  String? contentAfterSaveReload,
  SavedPostsChecksum checksumAfterSave,
  Set<String> idsAfterUnsave,
  Set<String> idsAfterUnsaveReload,
  SavedPostsChecksum checksumAfterUnsave,
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Saved Posts dual-backend parity (Firestore vs PowerSync, #1259)', () {
    late Directory tempDir;
    late String dbPath;
    late FakeFirebaseFirestore fakeFirestore;
    PowerSyncDatabase? activeDb;
    final uploadedOps = <Map<String, dynamic>>[];

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      resetSavedPostsRepositorySelection();
      tempDir = await Directory.systemTemp.createTemp('saved-posts-parity-1259-');
      dbPath = '${tempDir.path}/belong_saved_posts_parity.db';
      fakeFirestore = FakeFirebaseFirestore();
      uploadedOps.clear();
    });

    tearDown(() async {
      resetSavedPostsRepositorySelection();
      final db = activeDb;
      activeDb = null;
      if (db != null) await db.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    Future<PowerSyncDatabase> openPowerSyncDb({required bool uploadsEnabled}) async {
      final db = PowerSyncDatabase(
        schema: refugeSyncSchemaFor(savedPostsUploadsEnabled: uploadsEnabled),
        path: dbPath,
      );
      await db.initialize();
      activeDb = db;
      return db;
    }

    Future<void> drainUploads(PowerSyncDatabase db) async {
      final connector = GatewayPowerSyncConnector(
        gatewayBaseUrl: _gateway,
        powerSyncUrl: _powerSyncUrl,
        getIdToken: () async => 'parity-id-token',
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/api/auth/token')) {
            return http.Response(jsonEncode({'token': _syncJwt}), 200);
          }
          final decoded = jsonDecode(request.body);
          if (decoded is Map && decoded['crud'] is List) {
            for (final item in decoded['crud'] as List<dynamic>) {
              if (item is Map) {
                uploadedOps.add(Map<String, dynamic>.from(item));
              }
            }
          }
          return http.Response('{"ok":true}', 200);
        }),
      );
      await connector.uploadData(db);
    }

    Future<_LifecycleCheckpoints> runLifecycle(_BackendHarness harness) async {
      SharedPreferences.setMockInitialValues({});
      final postA = _samplePost('post-a', _expectedPostAContent);
      final postB = _samplePost('post-b', 'Second reflection kept after unsaving first.');

      // 1. Save two reflections.
      final repo1 = await harness.openRepository();
      final feed1 = LocalPostRepository(
        isDevMode: true,
        initialPosts: [postA, postB],
        savedPostsStore: SavedPostsStore(
          customUserId: _uid,
          environment: 'dev',
          savedPostsRepository: repo1,
        ),
      );
      await feed1.toggleSavePost(postId: postA.id);
      await feed1.toggleSavePost(postId: postB.id);

      final idsAfterSave = (await feed1.getSavedPosts()).map((p) => p.id).toSet();
      final checksumAfterSave = await repo1.aggregateChecksum(_uid);

      // 2. Simulate hard browser reload: clear local SharedPreferences and reopen store/DB.
      SharedPreferences.setMockInitialValues({});
      await harness.simulateHardReload();

      final repo2 = await harness.openRepository();
      final feed2 = LocalPostRepository(
        isDevMode: true,
        initialPosts: const [],
        savedPostsStore: SavedPostsStore(
          customUserId: _uid,
          environment: 'dev',
          savedPostsRepository: repo2,
        ),
      );
      final reloadedSaved = await feed2.getSavedPosts();
      final idsAfterSaveReload = reloadedSaved.map((p) => p.id).toSet();
      final contentAfterSaveReload = reloadedSaved
          .where((p) => p.id == postA.id)
          .map((p) => p.content)
          .firstOrNull;

      // 3. Unsave post-a while keeping post-b.
      await feed2.toggleSavePost(postId: postA.id);
      final idsAfterUnsave = (await feed2.getSavedPosts()).map((p) => p.id).toSet();
      final checksumAfterUnsave = await repo2.aggregateChecksum(_uid);

      // 4. Simulate second hard browser reload after unsave.
      SharedPreferences.setMockInitialValues({});
      await harness.simulateHardReload();

      final repo3 = await harness.openRepository();
      final feed3 = LocalPostRepository(
        isDevMode: true,
        initialPosts: const [],
        savedPostsStore: SavedPostsStore(
          customUserId: _uid,
          environment: 'dev',
          savedPostsRepository: repo3,
        ),
      );
      final idsAfterUnsaveReload = (await feed3.getSavedPosts()).map((p) => p.id).toSet();

      return (
        idsAfterSave: idsAfterSave,
        idsAfterSaveReload: idsAfterSaveReload,
        contentAfterSaveReload: contentAfterSaveReload,
        checksumAfterSave: checksumAfterSave,
        idsAfterUnsave: idsAfterUnsave,
        idsAfterUnsaveReload: idsAfterUnsaveReload,
        checksumAfterUnsave: checksumAfterUnsave,
      );
    }

    void expectParity(
      _LifecycleCheckpoints firestoreResult,
      _LifecycleCheckpoints powerSyncResult,
    ) {
      expect(firestoreResult.idsAfterSave, {'post-a', 'post-b'});
      expect(powerSyncResult.idsAfterSave, firestoreResult.idsAfterSave);

      expect(firestoreResult.idsAfterSaveReload, {'post-a', 'post-b'});
      expect(powerSyncResult.idsAfterSaveReload, firestoreResult.idsAfterSaveReload);
      expect(firestoreResult.contentAfterSaveReload, _expectedPostAContent);
      expect(powerSyncResult.contentAfterSaveReload, _expectedPostAContent);

      expect(powerSyncResult.checksumAfterSave.savedCount, 2);
      expect(powerSyncResult.checksumAfterSave.distinctPosts, 2);
      expect(
        powerSyncResult.checksumAfterSave.savedCount,
        firestoreResult.checksumAfterSave.savedCount,
      );
      expect(
        powerSyncResult.checksumAfterSave.distinctPosts,
        firestoreResult.checksumAfterSave.distinctPosts,
      );

      expect(firestoreResult.idsAfterUnsave, {'post-b'});
      expect(powerSyncResult.idsAfterUnsave, firestoreResult.idsAfterUnsave);

      expect(firestoreResult.idsAfterUnsaveReload, {'post-b'});
      expect(powerSyncResult.idsAfterUnsaveReload, firestoreResult.idsAfterUnsaveReload);

      expect(powerSyncResult.checksumAfterUnsave.savedCount, 1);
      expect(powerSyncResult.checksumAfterUnsave.distinctPosts, 1);
      expect(
        powerSyncResult.checksumAfterUnsave.savedCount,
        firestoreResult.checksumAfterUnsave.savedCount,
      );
      expect(
        powerSyncResult.checksumAfterUnsave.distinctPosts,
        firestoreResult.checksumAfterUnsave.distinctPosts,
      );
    }

    test(
      'save, unsave, and hard-reload state match across Firestore and default local PowerSync',
      () async {
        final firestoreResult = await runLifecycle(
          _BackendHarness(
            label: 'firestore',
            openRepository: () async =>
                FirestoreSavedPostsRepository(customFirestore: fakeFirestore),
            simulateHardReload: () async {},
          ),
        );

        final powerSyncResult = await runLifecycle(
          _BackendHarness(
            label: 'powersync-local-default',
            openRepository: () async {
              final db = activeDb ?? await openPowerSyncDb(uploadsEnabled: false);
              return PowerSyncSavedPostsRepository.synced(database: db);
            },
            simulateHardReload: () async {
              final db = activeDb;
              if (db != null) {
                await drainUploads(db);
                await db.close();
                activeDb = null;
              }
            },
          ),
        );

        expectParity(firestoreResult, powerSyncResult);
        // Default schema keeps belong_saved_posts local-only until gateway /batch supports it.
        expect(uploadedOps, isEmpty);
      },
    );

    test(
      'save, unsave, and hard-reload state match with opt-in PowerSync /batch uploads',
      () async {
        final firestoreResult = await runLifecycle(
          _BackendHarness(
            label: 'firestore',
            openRepository: () async =>
                FirestoreSavedPostsRepository(customFirestore: fakeFirestore),
            simulateHardReload: () async {},
          ),
        );

        final powerSyncResult = await runLifecycle(
          _BackendHarness(
            label: 'powersync-uploads-enabled',
            openRepository: () async {
              final db = activeDb ?? await openPowerSyncDb(uploadsEnabled: true);
              return PowerSyncSavedPostsRepository.synced(database: db);
            },
            simulateHardReload: () async {
              final db = activeDb;
              if (db != null) {
                await drainUploads(db);
                await db.close();
                activeDb = null;
              }
            },
          ),
        );

        expectParity(firestoreResult, powerSyncResult);

        // Opt-in uploads queue and send both PUT (save) and DELETE (unsave) for belong_saved_posts.
        expect(
          uploadedOps.any(
            (op) =>
                op['table'] == 'belong_saved_posts' &&
                op['op'] == 'PUT' &&
                op['id'] == '$_uid|post-a',
          ),
          isTrue,
        );
        expect(
          uploadedOps.any(
            (op) =>
                op['table'] == 'belong_saved_posts' &&
                op['op'] == 'PUT' &&
                op['id'] == '$_uid|post-b',
          ),
          isTrue,
        );
        expect(
          uploadedOps.any(
            (op) =>
                op['table'] == 'belong_saved_posts' &&
                op['op'] == 'DELETE' &&
                op['id'] == '$_uid|post-a',
          ),
          isTrue,
        );
      },
    );
  });
}
