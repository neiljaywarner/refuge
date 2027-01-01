import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/core/config/feature_votes_backend_mode.dart';
import 'package:refuge4serverpod/src/core/config/saved_posts_backend_mode.dart';
import 'package:refuge4serverpod/src/features/reflections/data/firestore_saved_posts_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_account_scope.dart';
import 'package:refuge4serverpod/src/features/reflections/data/posts_sync_providers.dart';
import 'package:refuge4serverpod/src/features/reflections/data/powersync_saved_posts_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/saved_posts_providers.dart';
import 'package:refuge4serverpod/src/features/reflections/data/saved_posts_store.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/post.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/saved_posts_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

Post _bookmarkPost(String id) => Post(
  id: id,
  authorName: 'Fellow Member',
  spaceKey: 'prayer',
  toneTag: '[Comfort Only]',
  content: 'Quiet bookmark for later reading.',
  timestamp: DateTime.utc(2026, 12, 20, 9),
  reactions: const {'peace': 1},
);

Map<String, dynamic> _savedData(Post post) => {
  ...post.copyWith(isSaved: true).toJson(),
  'id': post.id,
  'savedAt': DateTime.utc(2026, 12, 26, 10).toIso8601String(),
};

void main() {
  group('Saved posts BackendMode flag', () {
    test('unset, empty, and unknown defines resolve to Firestore', () {
      expect(resolveSavedPostsBackendMode(define: '', isProduction: false), BackendMode.firestore);
      expect(
        resolveSavedPostsBackendMode(define: 'firestore', isProduction: false),
        BackendMode.firestore,
      );
      expect(
        resolveSavedPostsBackendMode(define: 'unknown-backend', isProduction: false),
        BackendMode.firestore,
      );
    });

    test('configured PowerSync does not switch default Saved Posts off cloud bookmarks', () {
      refugePowerSyncBackendConfigured = true;
      resetSavedPostsRepositorySelection();
      addTearDown(resetPostsSyncSelection);
      addTearDown(resetSavedPostsRepositorySelection);
      final container = ProviderContainer(
        overrides: [appFlavorProvider.overrideWithValue(AppFlavor.dev)],
      );
      addTearDown(container.dispose);

      if (kSavedPostsBackendDefine.isEmpty || kSavedPostsBackendDefine == 'firestore') {
        expect(container.read(savedPostsBackendModeProvider), BackendMode.firestore);
        expect(container.read(savedPostsRepositoryProvider), isA<FirestoreSavedPostsRepository>());
        expect(
          resolveSavedPostsRepository(environment: 'dev'),
          isA<FirestoreSavedPostsRepository>(),
        );
      }
      expect(resolveSavedPostsBackendMode(define: '', isProduction: false), BackendMode.firestore);
      expect(
        resolveSavedPostsBackendMode(define: 'powersync', isProduction: false),
        BackendMode.powersync,
      );
    });

    test('compile-time define resolves through the same helper as runtime config', () {
      expect(
        configuredSavedPostsBackendMode(isProduction: false),
        resolveSavedPostsBackendMode(define: kSavedPostsBackendDefine, isProduction: false),
      );
    });

    test('production always resolves to Firestore', () {
      expect(
        resolveSavedPostsBackendMode(define: 'powersync', isProduction: true),
        BackendMode.firestore,
      );
      expect(
        resolveSavedPostsBackendMode(define: 'firestore', isProduction: true),
        BackendMode.firestore,
      );
    });

    test('explicit powersync is allowed only off production', () {
      expect(
        resolveSavedPostsBackendMode(define: 'powersync', isProduction: false),
        BackendMode.powersync,
      );
      expect(
        resolveSavedPostsBackendMode(define: 'POWERSYNC', isProduction: false),
        BackendMode.powersync,
      );
    });

    test('saved posts and feature votes defines stay independent', () {
      expect(
        resolveFeatureVotesBackendMode(define: 'firestore', isProduction: false),
        BackendMode.firestore,
      );
      expect(
        resolveSavedPostsBackendMode(define: 'powersync', isProduction: false),
        BackendMode.powersync,
      );
      expect(
        resolveSavedPostsBackendMode(define: 'firestore', isProduction: false),
        BackendMode.firestore,
      );
      expect(
        resolveFeatureVotesBackendMode(define: 'powersync', isProduction: false),
        BackendMode.powersync,
      );
    });
  });

  group('SavedPostsRepository contract', () {
    Future<void> exercise(SavedPostsRepository repo, {required String uid}) async {
      final post = _bookmarkPost('post-keep');
      await repo.save(uid: uid, postId: post.id, data: _savedData(post));
      expect(await repo.readSavedIds(uid), contains(post.id));

      final snapshots = await repo.readSavedSnapshots(uid);
      expect(snapshots, hasLength(1));
      expect(snapshots.single.postId, post.id);
      expect(snapshots.single.data['isSaved'], isTrue);
      expect(snapshots.single.data['id'], post.id);

      await repo.save(uid: uid, postId: post.id, data: _savedData(post));
      expect(await repo.readSavedIds(uid), {post.id});
      expect(await repo.readSavedSnapshots(uid), hasLength(1));

      await repo.save(uid: uid, postId: post.id, data: {'id': post.id});
      final merged = await repo.readSavedSnapshots(uid);
      expect(merged, hasLength(1));
      expect(merged.single.data['content'], post.content);
      expect(merged.single.data['isSaved'], isTrue);

      await repo.remove(uid: uid, postId: post.id);
      expect(await repo.readSavedIds(uid), isEmpty);
      expect(await repo.readSavedSnapshots(uid), isEmpty);
    }

    test('in-memory adapter saves, reads, removes, and stays idempotent', () async {
      await exercise(
        InMemorySavedPostsRepository(clock: () => DateTime.utc(2026, 12, 26, 10)),
        uid: 'uid-a',
      );
    });

    test('PowerSync stub saves, reads, removes, and stays idempotent', () async {
      await exercise(
        PowerSyncSavedPostsRepository(clock: () => DateTime.utc(2026, 12, 26, 10)),
        uid: 'uid-a',
      );
    });

    test('Firestore adapter saves, reads, removes, and stays idempotent', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = FirestoreSavedPostsRepository(customFirestore: firestore);
      await exercise(repo, uid: 'uid-a');
      final leftover = await firestore
          .collection('users')
          .doc('uid-a')
          .collection('saved_posts')
          .get();
      expect(leftover.docs, isEmpty);
    });

    test('Firestore adapter writes the same document fields as SavedPostsStore', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = FirestoreSavedPostsRepository(customFirestore: firestore);
      final post = _bookmarkPost('post-shape');
      await repo.save(uid: 'uid-a', postId: post.id, data: _savedData(post));
      final data =
          (await firestore
                  .collection('users')
                  .doc('uid-a')
                  .collection('saved_posts')
                  .doc(post.id)
                  .get())
              .data();
      expect(data?['id'], post.id);
      expect(data?['isSaved'], isTrue);
      expect(data?['content'], post.content);
      expect(data?['savedAt'], isA<String>());
      expect(DateTime.tryParse(data!['savedAt'] as String)?.isUtc, isTrue);
    });

    test('owner isolation keeps uid A bookmarks away from uid B', () async {
      Future<void> isolate(SavedPostsRepository repo) async {
        final post = _bookmarkPost('post-private');
        await repo.save(uid: 'uid-a', postId: post.id, data: _savedData(post));
        expect(await repo.readSavedIds('uid-a'), contains(post.id));
        expect(await repo.readSavedIds('uid-b'), isEmpty);
        expect(await repo.readSavedSnapshots('uid-b'), isEmpty);
      }

      await isolate(InMemorySavedPostsRepository());
      await isolate(PowerSyncSavedPostsRepository());
      await isolate(FirestoreSavedPostsRepository(customFirestore: FakeFirebaseFirestore()));
    });

    test('unavailable Firestore returns empty reads and no-ops writes', () async {
      final repo = FirestoreSavedPostsRepository();
      expect(await repo.readSavedIds('uid-a'), isEmpty);
      expect(await repo.readSavedSnapshots('uid-a'), isEmpty);
      await repo.save(uid: 'uid-a', postId: 'post-1', data: _savedData(_bookmarkPost('post-1')));
      await repo.remove(uid: 'uid-a', postId: 'post-1');
      expect(await repo.readSavedIds(''), isEmpty);
      await expectLater(repo.aggregateChecksum('uid-a'), throwsStateError);
    });

    test('sparse save without savedAt writes a new UTC timestamp', () async {
      Future<void> refresh(SavedPostsRepository repo, {DateTime Function()? clock}) async {
        final post = _bookmarkPost('post-stamp');
        final original = DateTime.utc(2026, 12, 20, 8);
        await repo.save(
          uid: 'uid-a',
          postId: post.id,
          data: {..._savedData(post), 'savedAt': original.toIso8601String()},
        );
        await repo.save(uid: 'uid-a', postId: post.id, data: {'id': post.id});
        final snapshot = (await repo.readSavedSnapshots('uid-a')).single;
        expect(snapshot.data['content'], post.content);
        expect(snapshot.savedAt, isNot(original));
        expect(snapshot.savedAt?.isUtc, isTrue);
        if (clock != null) expect(snapshot.savedAt, clock().toUtc());
      }

      DateTime memoryClock() => DateTime.utc(2026, 12, 26, 15);
      await refresh(InMemorySavedPostsRepository(clock: memoryClock), clock: memoryClock);
      await refresh(PowerSyncSavedPostsRepository(clock: memoryClock), clock: memoryClock);
      await refresh(FirestoreSavedPostsRepository(customFirestore: FakeFirebaseFirestore()));
    });

    test('explicit savedAt values stay unchanged', () async {
      Future<void> keep(SavedPostsRepository repo) async {
        final post = _bookmarkPost('post-keep-stamp');
        final stamped = DateTime.utc(2026, 12, 21, 9);
        await repo.save(
          uid: 'uid-a',
          postId: post.id,
          data: {..._savedData(post), 'savedAt': stamped.toIso8601String()},
        );
        expect((await repo.readSavedSnapshots('uid-a')).single.savedAt, stamped);
      }

      await keep(InMemorySavedPostsRepository(clock: () => DateTime.utc(2026, 12, 26, 15)));
      await keep(PowerSyncSavedPostsRepository(clock: () => DateTime.utc(2026, 12, 26, 15)));
      await keep(FirestoreSavedPostsRepository(customFirestore: FakeFirebaseFirestore()));
    });
  });

  group('SavedPostsChecksum', () {
    test('reports savedCount, distinctPosts, and latestSavedAt', () async {
      final repo = InMemorySavedPostsRepository(clock: () => DateTime.utc(2026, 12, 26, 12));
      await repo.save(
        uid: 'uid-a',
        postId: 'post-1',
        data: {
          ..._savedData(_bookmarkPost('post-1')),
          'savedAt': DateTime.utc(2026, 12, 20, 8).toIso8601String(),
        },
      );
      await repo.save(
        uid: 'uid-a',
        postId: 'post-2',
        data: {
          ..._savedData(_bookmarkPost('post-2')),
          'savedAt': DateTime.utc(2026, 12, 21, 9).toIso8601String(),
        },
      );
      final checksum = await repo.aggregateChecksum('uid-a');
      expect(checksum.savedCount, 2);
      expect(checksum.distinctPosts, 2);
      expect(checksum.latestSavedAt, DateTime.utc(2026, 12, 21, 9));
    });

    test('matches UTC and local timestamps that represent the same instant', () {
      final utc = DateTime.utc(2026, 12, 21, 9);
      final local = utc.toLocal();
      const empty = SavedPostsChecksum(savedCount: 0, distinctPosts: 0);
      final utcChecksum = SavedPostsChecksum(savedCount: 1, distinctPosts: 1, latestSavedAt: utc);
      final localChecksum = SavedPostsChecksum(
        savedCount: 1,
        distinctPosts: 1,
        latestSavedAt: local,
      );
      expect(empty.matches(const SavedPostsChecksum(savedCount: 0, distinctPosts: 0)), isTrue);
      expect(utcChecksum.matches(localChecksum), isTrue);
      expect(utcChecksum.matches(empty), isFalse);
    });
  });

  group('SavedPostsStore repository swap', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('default mode mirrors to Firestore the same way as today', () async {
      final firestore = FakeFirebaseFirestore();
      final store = SavedPostsStore(
        customFirestore: firestore,
        customUserId: 'uid-a',
        environment: 'dev',
      );
      final post = _bookmarkPost('post-default');
      await store.persistToggle(
        postId: post.id,
        isSaved: true,
        allSavedIds: {post.id},
        savedPosts: [post],
        toggledPost: post,
      );

      expect(await store.readSavedIds(), contains(post.id));
      expect((await store.readSavedPostSnapshots())[post.id]?.isSaved, isTrue);

      final mirrored =
          (await firestore
                  .collection('users')
                  .doc('uid-a')
                  .collection('saved_posts')
                  .doc(post.id)
                  .get())
              .data();
      expect(mirrored?['id'], post.id);
      expect(mirrored?['isSaved'], isTrue);
      expect(mirrored?['savedAt'], isA<String>());

      await store.persistToggle(
        postId: post.id,
        isSaved: false,
        allSavedIds: {},
        savedPosts: const [],
      );
      expect(await store.readSavedIds(), isEmpty);
      final removed = await firestore
          .collection('users')
          .doc('uid-a')
          .collection('saved_posts')
          .doc(post.id)
          .get();
      expect(removed.exists, isFalse);
    });

    test('injected PowerSync repository receives the mirror and Firestore stays empty', () async {
      final firestore = FakeFirebaseFirestore();
      final powersync = PowerSyncSavedPostsRepository(clock: () => DateTime.utc(2026, 12, 26, 11));
      final store = SavedPostsStore(
        customFirestore: firestore,
        customUserId: 'uid-a',
        environment: 'dev',
        savedPostsRepository: powersync,
      );
      final post = _bookmarkPost('post-powersync');
      await store.persistToggle(
        postId: post.id,
        isSaved: true,
        allSavedIds: {post.id},
        savedPosts: [post],
        toggledPost: post,
      );

      expect(await powersync.readSavedIds('uid-a'), contains(post.id));
      expect((await powersync.readSavedSnapshots('uid-a')).single.data['isSaved'], isTrue);
      final firestoreDocs = await firestore
          .collection('users')
          .doc('uid-a')
          .collection('saved_posts')
          .get();
      expect(firestoreDocs.docs, isEmpty);
      expect(await store.readSavedIds(), contains(post.id));
    });

    test('local prefs cache still works in Firestore and PowerSync modes', () async {
      Future<void> expectLocalCache(SavedPostsStore store, String postId) async {
        final post = _bookmarkPost(postId);
        await store.persistToggle(
          postId: post.id,
          isSaved: true,
          allSavedIds: {post.id},
          savedPosts: [post],
          toggledPost: post,
        );
        final prefs = await SharedPreferences.getInstance();
        final scope = localAccountScope(environment: 'dev', accountId: 'uid-a');
        expect(prefs.getStringList(savedPostIdsKeyForScope(scope)), contains(post.id));
        expect(prefs.getString(savedPostsCacheKeyForScope(scope)), contains(post.id));
        expect(await store.readSavedIds(), contains(post.id));
        expect((await store.readSavedPostSnapshots())[post.id]?.content, post.content);
      }

      await expectLocalCache(
        SavedPostsStore(
          customFirestore: FakeFirebaseFirestore(),
          customUserId: 'uid-a',
          environment: 'dev',
        ),
        'post-local-fs',
      );
      SharedPreferences.setMockInitialValues({});
      await expectLocalCache(
        SavedPostsStore(
          customUserId: 'uid-a',
          environment: 'dev',
          savedPostsRepository: PowerSyncSavedPostsRepository(),
        ),
        'post-local-ps',
      );
    });

    test('adoptAccount keeps bookmark buckets separate', () async {
      final store = SavedPostsStore(
        customFirestore: FakeFirebaseFirestore(),
        environment: 'dev',
        savedPostsRepository: InMemorySavedPostsRepository(),
      );
      store.adoptAccount('uid-a');
      final post = _bookmarkPost('post-scope');
      await store.persistToggle(
        postId: post.id,
        isSaved: true,
        allSavedIds: {post.id},
        savedPosts: [post],
        toggledPost: post,
      );
      expect(await store.readSavedIds(), contains(post.id));

      store.adoptAccount('uid-b');
      expect(await store.readSavedIds(), isEmpty);
      store.adoptAccount(null);
      expect(await store.readSavedIds(), isEmpty);
      store.adoptAccount('uid-a');
      expect(await store.readSavedIds(), contains(post.id));
    });

    test('account switch mid-toggle keeps writes on the original account', () async {
      final repo = InMemorySavedPostsRepository();
      final store = SavedPostsStore(environment: 'dev', savedPostsRepository: repo);
      store.adoptAccount('uid-a');
      final post = _bookmarkPost('post-race');
      final pending = store.persistToggle(
        postId: post.id,
        isSaved: true,
        allSavedIds: {post.id},
        savedPosts: [post],
        toggledPost: post,
      );
      store.adoptAccount('uid-b');
      await pending;

      final prefs = await SharedPreferences.getInstance();
      final scopeA = localAccountScope(environment: 'dev', accountId: 'uid-a');
      final scopeB = localAccountScope(environment: 'dev', accountId: 'uid-b');
      expect(prefs.getStringList(savedPostIdsKeyForScope(scopeA)), contains(post.id));
      expect(prefs.getString(savedPostsCacheKeyForScope(scopeA)), contains(post.id));
      expect(prefs.getStringList(savedPostIdsKeyForScope(scopeB)), isNull);
      expect(prefs.getString(savedPostsCacheKeyForScope(scopeB)), isNull);
      expect(await repo.readSavedIds('uid-a'), contains(post.id));
      expect(await repo.readSavedIds('uid-b'), isEmpty);
    });
  });

  group('saved posts providers', () {
    // PowerSync with no database bound falls back to Firestore instead of memory.
    Matcher adapterFor(BackendMode mode) => isA<FirestoreSavedPostsRepository>();

    test('selects the adapter that matches the active backend mode', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final mode = container.read(savedPostsBackendModeProvider);
      expect(container.read(savedPostsRepositoryProvider), adapterFor(mode));
    });

    test('explicit Firestore override selects the Firestore adapter', () {
      final container = ProviderContainer(
        overrides: [savedPostsBackendModeProvider.overrideWithValue(BackendMode.firestore)],
      );
      addTearDown(container.dispose);
      expect(container.read(savedPostsRepositoryProvider), isA<FirestoreSavedPostsRepository>());
    });

    test('PowerSync requested with no database bound uses Firestore, not memory', () {
      resetSavedPostsRepositorySelection();
      addTearDown(resetSavedPostsRepositorySelection);
      final container = ProviderContainer(
        overrides: [savedPostsBackendModeProvider.overrideWithValue(BackendMode.powersync)],
      );
      addTearDown(container.dispose);
      final repo = container.read(savedPostsRepositoryProvider);
      expect(repo, isA<FirestoreSavedPostsRepository>());
      expect(repo, isNot(isA<PowerSyncSavedPostsRepository>()));
    });

    test('production flavor keeps the Firestore adapter', () {
      final container = ProviderContainer(
        overrides: [appFlavorProvider.overrideWithValue(AppFlavor.prod)],
      );
      addTearDown(container.dispose);
      expect(container.read(savedPostsBackendModeProvider), BackendMode.firestore);
      expect(container.read(savedPostsRepositoryProvider), isA<FirestoreSavedPostsRepository>());
    });

    test('non-Riverpod resolver treats environment prod as production', () {
      expect(
        resolveSavedPostsRepository(environment: 'prod'),
        isA<FirestoreSavedPostsRepository>(),
      );
      expect(
        resolveSavedPostsRepository(environment: 'dev'),
        adapterFor(configuredSavedPostsBackendMode(isProduction: false)),
      );
      final override = InMemorySavedPostsRepository();
      expect(resolveSavedPostsRepository(environment: 'prod', override: override), same(override));
    });
  });
}
