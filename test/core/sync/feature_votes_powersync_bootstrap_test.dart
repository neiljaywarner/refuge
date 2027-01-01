import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:powersync/powersync.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/core/sync/feature_votes_powersync_bootstrap.dart';
import 'package:refuge4serverpod/src/core/sync/feature_votes_sync_schema.dart';
import 'package:refuge4serverpod/src/features/feedback/data/feature_votes_providers.dart';
import 'package:refuge4serverpod/src/features/feedback/data/firestore_feature_votes_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/data/powersync_feature_votes_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/domain/feature_votes_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/powersync_saved_posts_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/saved_posts_providers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('resolveFeatureVotesSyncEndpointConfig', () {
    test('returns null in production even when defines and web origin are provided', () {
      final config = resolveFeatureVotesSyncEndpointConfig(
        flavor: .prod,
        gatewayBaseUrlDefine: 'https://preprod.example.com',
        powerSyncUrlDefine: 'https://preprod.example.com',
        webOrigin: Uri.parse('https://preprod.example.com'),
      );
      expect(config, isNull);
    });

    test('uses explicit HTTPS defines in non-prod', () {
      final config = resolveFeatureVotesSyncEndpointConfig(
        flavor: .dev,
        gatewayBaseUrlDefine: 'https://gateway.example.com',
        powerSyncUrlDefine: 'https://sync.example.com',
      );
      expect(config?.gatewayBaseUrl, 'https://gateway.example.com');
      expect(config?.powerSyncUrl, 'https://sync.example.com');
    });

    test('falls back to secure webOrigin when defines are empty', () {
      final config = resolveFeatureVotesSyncEndpointConfig(
        flavor: .dev,
        gatewayBaseUrlDefine: '',
        powerSyncUrlDefine: '',
        webOrigin: Uri.parse('https://belong-dev.refugesite.com/feed'),
      );
      expect(config?.gatewayBaseUrl, 'https://belong-dev.refugesite.com');
      expect(config?.powerSyncUrl, 'https://belong-dev.refugesite.com');
    });

    test('rejects insecure non-loopback HTTP origins', () {
      final config = resolveFeatureVotesSyncEndpointConfig(
        flavor: .dev,
        gatewayBaseUrlDefine: 'http://insecure.example.com',
        powerSyncUrlDefine: 'http://insecure.example.com',
      );
      expect(config, isNull);
    });
  });

  group('bootstrapFeatureVotesPowerSync', () {
    test('returns null in production and never opens a database', () async {
      var opened = false;
      final handle = await bootstrapFeatureVotesPowerSync(
        flavor: .prod,
        backendMode: .powersync,
        endpointConfig: const RefugeSyncEndpointConfig(
          gatewayBaseUrl: 'https://preprod.example.com',
          powerSyncUrl: 'https://preprod.example.com',
        ),
        openDatabase: ({required schema, required path}) {
          opened = true;
          return PowerSyncDatabase(schema: schema, path: path);
        },
      );
      expect(handle, isNull);
      expect(opened, isFalse);
    });

    test('returns null when backend mode is firestore', () async {
      var opened = false;
      final handle = await bootstrapFeatureVotesPowerSync(
        flavor: .dev,
        backendMode: .firestore,
        endpointConfig: const RefugeSyncEndpointConfig(
          gatewayBaseUrl: 'https://preprod.example.com',
          powerSyncUrl: 'https://preprod.example.com',
        ),
        openDatabase: ({required schema, required path}) {
          opened = true;
          return PowerSyncDatabase(schema: schema, path: path);
        },
      );
      expect(handle, isNull);
      expect(opened, isFalse);
    });

    test('returns null instead of blocking startup when initialization stalls', () async {
      final tempDir = Directory.systemTemp.createTempSync('belong_ps_stall_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final handle = await bootstrapFeatureVotesPowerSync(
        flavor: .dev,
        backendMode: .powersync,
        endpointConfig: const RefugeSyncEndpointConfig(
          gatewayBaseUrl: 'https://gateway.example.test',
          powerSyncUrl: 'https://sync.invalid',
        ),
        authUids: const Stream.empty(),
        databasePath: '${tempDir.path}/stall.db',
        initializeDatabase: (_) => Completer<void>().future,
        initializeTimeout: const Duration(milliseconds: 50),
      ).timeout(const Duration(seconds: 5));

      expect(handle, isNull);
    });

    test('a stalled path lookup does not block startup or open a database later', () async {
      final path = Completer<String>();
      var opened = false;

      final handle = await bootstrapFeatureVotesPowerSync(
        flavor: .dev,
        backendMode: .powersync,
        endpointConfig: const RefugeSyncEndpointConfig(
          gatewayBaseUrl: 'https://gateway.example.test',
          powerSyncUrl: 'https://sync.invalid',
        ),
        authUids: const Stream.empty(),
        databasePath: path.future,
        openDatabase: ({required schema, required path}) {
          opened = true;
          return PowerSyncDatabase(schema: schema, path: path);
        },
        initializeTimeout: const Duration(milliseconds: 50),
      ).timeout(const Duration(seconds: 5));
      expect(handle, isNull);

      path.complete('unused.db');
      await pumpEventQueue();
      expect(opened, isFalse);
    });

    test('opens real local PowerSync DB and activates synced FeatureVotesRepository', () async {
      final tempDir = Directory.systemTemp.createTempSync('belong_ps_bootstrap_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final dbPath = '${tempDir.path}/feature_votes_bootstrap.db';

      final handle = await bootstrapFeatureVotesPowerSync(
        flavor: .dev,
        backendMode: .powersync,
        endpointConfig: const RefugeSyncEndpointConfig(
          gatewayBaseUrl: 'https://belong-dev.refugesite.com',
          powerSyncUrl: 'https://belong-dev.refugesite.com',
        ),
        getIdToken: (_) async => null,
        authUids: const Stream.empty(),
        databasePath: dbPath,
      );

      expect(handle, isNotNull);
      addTearDown(() async => handle!.dispose());

      final container = ProviderContainer(
        overrides: [
          appFlavorProvider.overrideWithValue(.dev),
          backendModeProvider.overrideWithValue(.powersync),
          featureVotesSyncDatabaseProvider.overrideWithValue(handle!.database),
        ],
      );
      addTearDown(container.dispose);

      final repo = container.read(featureVotesRepositoryProvider);
      expect(repo, isA<PowerSyncFeatureVotesRepository>());
      expect((repo as PowerSyncFeatureVotesRepository).usesLocalSyncStore, isTrue);

      Future<FeatureVoteRecord> voteAs(String uid) =>
          repo.vote(featureId: 'planned-powersync-live', voterId: uid, wantVoted: true);
      Future<void> setOwner(String uid) async {
        await handle.database.execute('DELETE FROM sync_owner');
        await handle.database.execute('INSERT INTO sync_owner (id, uid) VALUES (?, ?)', [
          'owner',
          uid,
        ]);
      }

      // The next member votes before the handoff finishes, then the previous one votes late.
      await setOwner('member-0');
      await expectLater(voteAs('member-1'), throwsStateError);
      await setOwner('member-1');
      await expectLater(voteAs('member-0'), throwsStateError);
      expect(await handle.database.getNextCrudTransaction(), isNull);

      final voted = await voteAs('member-1');
      expect(voted.votes, 1);
      expect(voted.voterIds, ['member-1']);
    });

    for (final restart in [false, true]) {
      test(
        'a member switch ${restart ? 'after a restart ' : ''}uses the new token and drops the old queue',
        () async {
          final tempDir = Directory.systemTemp.createTempSync('belong_ps_switch_');
          addTearDown(() => tempDir.deleteSync(recursive: true));
          final authUids = StreamController<String?>.broadcast();
          addTearDown(authUids.close);
          final uploads = <({String? authorization, String body})>[];
          var acceptUploads = false;

          Future<FeatureVotesPowerSyncHandle> start() async =>
              (await bootstrapFeatureVotesPowerSync(
                flavor: .dev,
                backendMode: .powersync,
                endpointConfig: const RefugeSyncEndpointConfig(
                  gatewayBaseUrl: 'https://gateway.example.test',
                  powerSyncUrl: 'https://sync.invalid',
                ),
                getIdToken: (uid) async => 'id-$uid',
                authUids: authUids.stream,
                databasePath: '${tempDir.path}/switch.db',
                httpClient: MockClient((request) async {
                  if (request.url.path == '/api/auth/token') {
                    final idToken = (jsonDecode(request.body) as Map)['firebaseIdToken'];
                    return http.Response(jsonEncode({'token': 'jwt-$idToken'}), 200);
                  }
                  if (!acceptUploads) return http.Response('', 503);
                  uploads.add((
                    authorization: request.headers['authorization'],
                    body: request.body,
                  ));
                  return http.Response('{}', 200);
                }),
              ))!;
          var handle = await start();
          addTearDown(() => handle.dispose());

          Future<void> insertVote(String id) => handle.database.execute(
            'INSERT INTO feature_votes (id, votes, voter_ids, updated_at) VALUES (?, ?, ?, ?)',
            [id, 1, '[]', '2026-12-27T00:00:00.000Z'],
          );
          Future<void> until(FutureOr<bool> Function() done) async {
            final deadline = DateTime.now().add(const Duration(seconds: 15));
            while (!await done()) {
              if (DateTime.now().isAfter(deadline)) fail('Timed out');
              await Future<void>.delayed(const Duration(milliseconds: 25));
            }
          }

          authUids.add('member-a');
          await insertVote('vote-from-a');
          final bookmarks = PowerSyncSavedPostsRepository.synced(database: handle.database);
          await bookmarks.save(uid: 'member-a', postId: 'post-1', data: const {});
          await Future<void>.delayed(const Duration(milliseconds: 300));
          authUids.add(null);
          if (restart) {
            await handle.dispose();
            handle = await start();
          }
          authUids.add('member-b');
          await until(() async => await handle.database.getNextCrudTransaction() == null);

          final kept = PowerSyncSavedPostsRepository.synced(database: handle.database);
          expect(await kept.readSavedIds('member-a'), isEmpty);
          expect(await kept.readSavedIds('member-b'), isEmpty);

          acceptUploads = true;
          await insertVote('vote-from-b');
          await kept.save(
            uid: 'member-b',
            postId: 'post-2',
            data: const {'content': 'member-b bookmark'},
          );
          await until(
            () =>
                uploads.any((upload) => upload.body.contains('vote-from-b')) &&
                uploads.any((upload) => upload.body.contains('belong_saved_posts')),
          );

          expect(uploads.map((upload) => upload.authorization).toSet(), {'Bearer jwt-id-member-b'});
          expect(uploads.any((upload) => upload.body.contains('vote-from-a')), isFalse);
          expect(uploads.any((upload) => upload.body.contains('post-1')), isFalse);
          expect(uploads.any((upload) => upload.body.contains('vote-from-b')), isTrue);
          expect(
            uploads.any(
              (upload) =>
                  upload.body.contains('belong_saved_posts') &&
                  upload.body.contains('member-b|post-2'),
            ),
            isTrue,
          );
        },
      );
    }

    test('shouldOpenStartupPowerSyncDatabase honors Saved Posts independently (#1213)', () {
      expect(
        shouldOpenStartupPowerSyncDatabase(
          isProduction: false,
          featureVotesBackendMode: .firestore,
          savedPostsBackendMode: .powersync,
        ),
        isTrue,
      );
      expect(
        shouldOpenStartupPowerSyncDatabase(
          isProduction: false,
          featureVotesBackendMode: .firestore,
          savedPostsBackendMode: .firestore,
        ),
        isFalse,
      );
      expect(
        shouldOpenStartupPowerSyncDatabase(
          isProduction: true,
          featureVotesBackendMode: .powersync,
          savedPostsBackendMode: .powersync,
          postsBackendMode: .powersync,
          commentsBackendMode: .powersync,
        ),
        isFalse,
      );
    });

    test(
      'opens startup PowerSync DB for Saved Posts while Feature Votes stays on Firestore (#1213)',
      () async {
        resetSavedPostsRepositorySelection();
        addTearDown(resetSavedPostsRepositorySelection);
        final tempDir = Directory.systemTemp.createTempSync('belong_ps_saved_only_');
        addTearDown(() {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        });

        final openSyncDatabase = shouldOpenStartupPowerSyncDatabase(
          isProduction: false,
          featureVotesBackendMode: .firestore,
          savedPostsBackendMode: .powersync,
        );
        expect(openSyncDatabase, isTrue);

        final handle = await bootstrapFeatureVotesPowerSync(
          flavor: .dev,
          backendMode: openSyncDatabase ? .powersync : .firestore,
          endpointConfig: const RefugeSyncEndpointConfig(
            gatewayBaseUrl: 'https://belong-dev.refugesite.com',
            powerSyncUrl: 'https://belong-dev.refugesite.com',
          ),
          getIdToken: (_) async => null,
          authUids: const Stream.empty(),
          databasePath: '${tempDir.path}/saved_posts_only.db',
        );
        expect(handle, isNotNull);
        addTearDown(() async => handle!.dispose());

        bindSavedPostsDatabase(handle!.database);

        final container = ProviderContainer(
          overrides: [
            appFlavorProvider.overrideWithValue(.dev),
            backendModeProvider.overrideWithValue(.firestore),
            savedPostsBackendModeProvider.overrideWithValue(.powersync),
          ],
        );
        addTearDown(container.dispose);

        expect(
          container.read(featureVotesRepositoryProvider),
          isA<FirestoreFeatureVotesRepository>(),
        );
        final savedRepo = container.read(savedPostsRepositoryProvider);
        expect(savedRepo, isA<PowerSyncSavedPostsRepository>());
        expect((savedRepo as PowerSyncSavedPostsRepository).usesLocalSyncStore, isTrue);

        await savedRepo.save(
          uid: 'member-a',
          postId: 'post-1213',
          data: const {'content': 'Saved while votes stay on Firestore'},
        );
        expect(await savedRepo.readSavedIds('member-a'), {'post-1213'});
        final pending = await handle.database.getNextCrudTransaction();
        expect(pending, isNotNull);
        expect(pending!.crud.single.table, 'belong_saved_posts');
        expect(pending.crud.single.op, UpdateType.put);
      },
    );
  });
}
