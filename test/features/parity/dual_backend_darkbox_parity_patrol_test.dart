import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:patrol_finders/patrol_finders.dart';
import 'package:powersync/powersync.dart';
import 'package:refuge4serverpod/main.dart';
import 'package:refuge4serverpod/src/core/config/feature_votes_backend_mode.dart' as sync_mode;
import 'package:refuge4serverpod/src/core/sync/gateway_powersync_connector.dart';
import 'package:refuge4serverpod/src/core/sync/saved_posts_sync_schema.dart';
import 'package:refuge4serverpod/src/features/feedback/data/feature_votes_providers.dart';
import 'package:refuge4serverpod/src/features/feedback/data/feature_voting_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/data/powersync_feature_votes_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/data/vote_storage_service.dart';
import 'package:refuge4serverpod/src/features/profile/data/profile_storage_service.dart';
import 'package:refuge4serverpod/src/features/reflections/data/powersync_saved_posts_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/saved_posts_providers.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/saved_posts_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _parityUid = 'parity-member';
const _gateway = 'https://gateway.example.test';
const _powerSyncUrl = 'https://sync.example.test';
const _syncJwt = 'eyJhbGciOiJub25lIn0.eyJleHAiOjE5OTk5OTk5OTl9.sig';

final class _ParityTarget {
  const _ParityTarget({required this.label, required this.mode, required this.votingTarget});

  final String label;
  final sync_mode.BackendMode mode;
  final BackendTarget votingTarget;
}

const _targets = [
  _ParityTarget(label: 'firestore', mode: .firestore, votingTarget: BackendTarget.inMemory),
  _ParityTarget(label: 'powersync', mode: .powersync, votingTarget: BackendTarget.firebase),
];

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    VoteStorageService.instance.clear();
    ProfileStorageService.instance.clear();
    resetSavedPostsRepositorySelection();
  });

  tearDown(() {
    VoteStorageService.instance.clear();
    ProfileStorageService.instance.clear();
    resetSavedPostsRepositorySelection();
  });

  Future<void> pumpParityApp(
    PatrolTester $, {
    required _ParityTarget target,
    required SavedPostsRepository savedPostsRepo,
    LocalPostRepository? repository,
  }) async {
    $.tester.view.physicalSize = const Size(430, 1600);
    $.tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      $.tester.view.resetPhysicalSize();
      $.tester.view.resetDevicePixelRatio();
    });

    await $.pumpWidgetAndSettle(
      RefugeApp(
        repository: repository ?? LocalPostRepository(isDevMode: true),
        enforceSignIn: false,
        overrides: [
          backendModeProvider.overrideWithValue(target.mode),
          savedPostsBackendModeProvider.overrideWithValue(target.mode),
          savedPostsRepositoryProvider.overrideWithValue(savedPostsRepo),
          featureVotesMemberIdProvider.overrideWithValue(() => _parityUid),
          featureVotingBackendTargetProvider.overrideWithValue(target.votingTarget),
        ],
      ),
    );
  }

  for (final target in _targets) {
    group('Dual-backend dark-box parity [${target.label}]', () {
      patrolWidgetTest('spaces, reflection publishing, and care reactions match', ($) async {
        final savedRepo = target.mode == .powersync
            ? PowerSyncSavedPostsRepository()
            : InMemorySavedPostsRepository();
        await pumpParityApp($, target: target, savedPostsRepo: savedRepo);

        expect($('Refuge'), findsOneWidget);
        expect($('David M. (UK)'), findsOneWidget);

        await $(const Key('space_switcher_popup_button')).tap();
        await $('📖 Weekly Study').tap();
        expect($('Pastor Thomas (Melbourne)'), findsOneWidget);
        expect($('David M. (UK)'), findsNothing);

        await $(const Key('space_switcher_popup_button')).tap();
        await $('🙏 Prayer Sanctuary').tap();
        expect($('David M. (UK)'), findsOneWidget);

        const reflection = 'Dark-box parity reflection verified end to end.';
        await $(const Key('reflection_composer_input')).tap();
        await $.pumpAndSettle();
        await $(const Key('reflection_composer_input')).enterText(reflection);
        await $('Publish Reflection').tap();
        await $.pumpAndSettle();

        expect($(reflection), findsOneWidget);

        await $('6 Praying').tap();
        await $.pumpAndSettle();
        expect($('7 Praying'), findsOneWidget);
        expect($('6 Praying'), findsNothing);
      });

      patrolWidgetTest('Saved Posts persist across restart with matching checksum', ($) async {
        final savedRepo = target.mode == .powersync
            ? PowerSyncSavedPostsRepository()
            : InMemorySavedPostsRepository();
        final repo1 = LocalPostRepository(isDevMode: true);
        await pumpParityApp($, target: target, savedPostsRepo: savedRepo, repository: repo1);

        await savedRepo.save(
          uid: _parityUid,
          postId: '1',
          data: const {'content': 'Saved parity reflection', 'isSaved': true},
        );
        await repo1.toggleSavePost(postId: '1');

        final checksumBefore = await savedRepo.aggregateChecksum(_parityUid);
        expect(checksumBefore.savedCount, 1);
        expect(checksumBefore.distinctPosts, 1);

        final repo2 = LocalPostRepository(isDevMode: true);
        await pumpParityApp($, target: target, savedPostsRepo: savedRepo, repository: repo2);
        final savedAfterRestart = await repo2.getSavedPosts();
        expect(savedAfterRestart.map((p) => p.id), contains('1'));

        final checksumAfter = await savedRepo.aggregateChecksum(_parityUid);
        expect(checksumAfter.savedCount, 1);
        expect(checksumAfter.distinctPosts, 1);
      });

      patrolWidgetTest('Vote & Feedback sheet renders roadmap and records a vote', ($) async {
        final savedRepo = target.mode == .powersync
            ? PowerSyncSavedPostsRepository()
            : InMemorySavedPostsRepository();
        await pumpParityApp($, target: target, savedPostsRepo: savedRepo);

        await $('Vote & Feedback').tap();
        await $.pumpAndSettle();

        expect($('Belong Roadmap & Feedback'), findsOneWidget);
        expect($('Actually Autistic Events Calendar'), findsOneWidget);
        expect($('Google Sign-In (Good Auth)'), findsOneWidget);

        await $.tester.dragUntilVisible(
          find.byKey(const Key('vote_button_planned-native-store-apps')),
          find.byType(ListView).first,
          const Offset(0, -120),
        );
        await $.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('vote_button_planned-native-store-apps')),
            matching: find.text('0'),
          ),
          findsOneWidget,
        );

        await $(const Key('vote_button_planned-native-store-apps')).tap();
        await $.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('vote_button_planned-native-store-apps')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
      });

      patrolWidgetTest('Messages and Search views render cleanly (#1249 / #1247 parity prep)', (
        $,
      ) async {
        final savedRepo = target.mode == .powersync
            ? PowerSyncSavedPostsRepository()
            : InMemorySavedPostsRepository();
        await pumpParityApp($, target: target, savedPostsRepo: savedRepo);

        await $('Messages').tap();
        await $.pumpAndSettle();
        expect($.tester.takeException(), isNull);
        expect(find.byType(ErrorWidget), findsNothing);

        await $('Search').tap();
        await $.pumpAndSettle();
        expect($.tester.takeException(), isNull);
        expect(find.byType(ErrorWidget), findsNothing);
      });
    });
  }

  group('PowerSync SQLite real-store parity (outside FakeAsync)', () {
    test('Saved Posts checksum matches in-memory adapter and /batch 403 drains ps_crud', () async {
      final tempDir = await Directory.systemTemp.createTemp('refuge-parity-ps-');
      final db = PowerSyncDatabase(
        schema: refugeSyncSchemaFor(savedPostsUploadsEnabled: true),
        path: '${tempDir.path}/parity.db',
      );
      await db.initialize();
      addTearDown(() async {
        await db.close();
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      final memSaved = InMemorySavedPostsRepository(clock: () => DateTime.utc(2026, 12, 28, 12));
      final psSaved = PowerSyncSavedPostsRepository.synced(
        database: db,
        clock: () => DateTime.utc(2026, 12, 28, 12),
      );
      const payload = {
        'content': 'Saved parity reflection',
        'isSaved': true,
        'savedAt': '2026-12-28T12:00:00.000Z',
      };
      await memSaved.save(uid: _parityUid, postId: '1', data: payload);
      await psSaved.save(uid: _parityUid, postId: '1', data: payload);

      final memSum = await memSaved.aggregateChecksum(_parityUid);
      final psSum = await psSaved.aggregateChecksum(_parityUid);
      expect(psSum.matches(memSum), isTrue);

      // Drain the saved-posts upload row before testing feature_votes HTTP 403 handling.
      while (true) {
        final prior = await db.getNextCrudTransaction();
        if (prior == null) break;
        await prior.complete();
      }

      final psVotes = PowerSyncFeatureVotesRepository.synced(database: db);
      await psVotes.vote(
        featureId: 'planned-native-store-apps',
        voterId: _parityUid,
        wantVoted: true,
      );
      final pending = await db.getNextCrudTransaction();
      expect(pending, isNotNull);
      expect(pending!.crud.any((entry) => entry.table == 'feature_votes'), isTrue);

      GatewayUploadFailure? rejected;
      final connector = GatewayPowerSyncConnector(
        gatewayBaseUrl: _gateway,
        powerSyncUrl: _powerSyncUrl,
        getIdToken: () async => 'parity-id-token',
        onUploadRejected: (failure) => rejected = failure,
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/api/auth/token')) {
            return http.Response(jsonEncode({'token': _syncJwt}), 200);
          }
          return http.Response('{"error":"demo_read_only"}', 403);
        }),
      );

      await expectLater(connector.uploadData(db), throwsA(isA<GatewayUploadRejectedException>()));
      expect(rejected, isNotNull);
      expect(rejected!.statusCode, 403);
      expect(await db.getNextCrudTransaction(), isNull);
    });
  });
}
