import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:refuge4serverpod/src/features/profile/domain/member_profile.dart';
import 'package:refuge4serverpod/src/features/reflections/data/appwrite_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_account_scope.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/pending_delete_store.dart';
import 'package:refuge4serverpod/src/features/reflections/data/pending_post_outbox.dart';
import 'package:refuge4serverpod/src/features/reflections/data/post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/saved_posts_store.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/post.dart';
import 'package:refuge4serverpod/src/features/reflections/presentation/delete_own_reflection_dialog.dart';
import 'package:refuge4serverpod/src/features/reflections/presentation/reflection_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockFirestore extends Mock implements FirebaseFirestore {}

// ignore: subtype_of_sealed_class
class _MockCollection extends Mock implements CollectionReference<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _MockDoc extends Mock implements DocumentReference<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _MockQuery extends Mock implements Query<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _MockQuerySnapshot extends Mock implements QuerySnapshot<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _MockDocSnapshot extends Mock implements DocumentSnapshot<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _MockQueryDoc extends Mock implements QueryDocumentSnapshot<Map<String, dynamic>> {}

class _GatedDeleteStore extends PendingDeleteStore {
  _GatedDeleteStore() : super(environment: 'dev', memory: {});

  Completer<void>? readGate;
  Completer<void>? readEntered;

  @override
  Future<Set<String>?> idsIfAvailable({String? storageKey}) async {
    final ids = await super.idsIfAvailable(storageKey: storageKey);
    final gate = readGate;
    if (gate != null) {
      final entered = readEntered;
      if (entered != null && !entered.isCompleted) entered.complete();
      await gate.future;
    }
    return ids;
  }
}

class _RestoreFailOutbox extends PendingPostOutbox {
  _RestoreFailOutbox() : super(memory: {});

  var failEnqueue = false;

  @override
  Future<bool> enqueue(Post post, {String? storageKey}) async {
    if (failEnqueue) return false;
    return super.enqueue(post, storageKey: storageKey);
  }
}

class _CancelFailDeleteStore extends PendingDeleteStore {
  _CancelFailDeleteStore() : super(memory: {});

  var failRemove = false;

  @override
  Future<bool> remove(String postId, {String? storageKey}) async {
    if (failRemove) return false;
    return super.remove(postId, storageKey: storageKey);
  }
}

void main() {
  setUpAll(() {
    registerFallbackValue(const GetOptions(source: Source.server));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('isOwnReflection', () {
    test('matches a signed-in author id', () {
      expect(
        isOwnReflection(
          postAuthorId: 'member-1',
          postAuthorName: 'Fellow Member',
          isSignedIn: true,
          currentUserId: 'member-1',
          currentDisplayName: 'Fellow Member',
        ),
        isTrue,
      );
    });

    test('does not match another signed-in author', () {
      expect(
        isOwnReflection(
          postAuthorId: 'member-2',
          postAuthorName: 'Fellow Member',
          isSignedIn: true,
          currentUserId: 'member-1',
          currentDisplayName: 'Fellow Member',
        ),
        isFalse,
      );
    });

    test('matches a guest post by display name', () {
      expect(
        isOwnReflection(
          postAuthorId: null,
          postAuthorName: 'Fellowship Member',
          isSignedIn: false,
          currentUserId: 'guest',
          currentDisplayName: 'Fellowship Member',
        ),
        isTrue,
      );
    });
  });

  testWidgets('delete dialog cancel keeps the reflection', (tester) async {
    var confirmed = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                confirmed = await DeleteOwnReflectionDialog.show(context);
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsIdentifier('delete_own_reflection_dialog'), findsOneWidget);
    await tester.tap(find.byKey(const Key('delete_own_reflection_cancel_button')));
    await tester.pumpAndSettle();
    expect(confirmed, isFalse);
  });

  testWidgets('own guest reflection shows delete and removes the post', (tester) async {
    final repository = LocalPostRepository(
      initialPosts: [
        Post(
          id: 'own-1',
          authorName: 'Fellowship Member',
          spaceKey: 'prayer',
          toneTag: 'Gentle',
          content: 'A quiet guest reflection.',
          timestamp: DateTime.utc(2026, 1, 1),
          reactions: const {},
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          postRepositoryProvider.overrideWithValue(repository),
          memberProfileProvider.overrideWith(_GuestProfile.new),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ReflectionCard(
              post: (await repository.getPosts(spaceKey: 'prayer')).single,
              isContrast: false,
              onAddReaction: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.bySemanticsIdentifier('delete_own_reflection_button'), findsOneWidget);
    await tester.tap(find.byKey(const Key('delete_own_reflection_button_own-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete_own_reflection_confirm_button')));
    await tester.pumpAndSettle();

    expect(await repository.getPosts(spaceKey: 'prayer'), isEmpty);
  });

  testWidgets('a second delete tap before confirmation opens only one dialog', (tester) async {
    final repository = LocalPostRepository(
      initialPosts: [
        Post(
          id: 'own-guard',
          authorName: 'Fellowship Member',
          spaceKey: 'prayer',
          toneTag: 'Gentle',
          content: 'Guard this reflection.',
          timestamp: DateTime.utc(2026, 1, 1),
          reactions: const {},
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          postRepositoryProvider.overrideWithValue(repository),
          memberProfileProvider.overrideWith(_GuestProfile.new),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ReflectionCard(
              post: (await repository.getPosts(spaceKey: 'prayer')).single,
              isContrast: false,
              onAddReaction: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final deleteButton = tester.widget<IconButton>(
      find.byKey(const Key('delete_own_reflection_button_own-guard')),
    );
    deleteButton.onPressed!();
    deleteButton.onPressed!();
    await tester.pumpAndSettle();

    expect(find.text('Delete this reflection?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('delete_own_reflection_cancel_button')));
    await tester.pumpAndSettle();
    expect(await repository.getPosts(spaceKey: 'prayer'), isNotEmpty);
  });

  test('local repository deletePost removes one reflection', () async {
    final repository = LocalPostRepository(
      initialPosts: [
        Post(
          id: 'keep-1',
          authorName: 'David M.',
          spaceKey: 'prayer',
          toneTag: 'Gentle',
          content: 'Keep this.',
          timestamp: DateTime.utc(2026, 1, 1),
          reactions: const {},
        ),
        Post(
          id: 'drop-1',
          authorName: 'Fellowship Member',
          spaceKey: 'prayer',
          toneTag: 'Gentle',
          content: 'Remove this.',
          timestamp: DateTime.utc(2026, 1, 2),
          reactions: const {},
        ),
      ],
    );

    await repository.deletePost(postId: 'drop-1');
    final remaining = await repository.getPosts(spaceKey: 'prayer');
    expect(remaining.map((post) => post.id), ['keep-1']);
  });

  test('deletePost clears a saved snapshot so restart does not restore it', () async {
    final post = Post(
      id: 'saved-own',
      authorName: 'Fellowship Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Keep this private until delete.',
      timestamp: DateTime.utc(2026, 1, 3),
      reactions: const {},
    );
    final repository = LocalPostRepository(initialPosts: [post]);
    await repository.toggleSavePost(postId: 'saved-own');
    expect(await repository.getSavedPosts(), isNotEmpty);

    await repository.deletePost(postId: 'saved-own');
    expect(await repository.getSavedPosts(), isEmpty);

    final restarted = LocalPostRepository(initialPosts: []);
    expect(await restarted.getSavedPosts(), isEmpty);
  });

  test('cloud delete removes the Firestore document and pending outbox row', () async {
    final fs = FakeFirebaseFirestore();
    await fs.collection('reflections_dev').doc('cloud-own').set({
      'authorName': 'Fellow Member',
      'spaceKey': 'prayer',
      'content': 'Cloud reflection.',
      'createdAt': '2026-11-10T03:00:00.000Z',
      'toneTag': '[Support]',
      'reactions': {'relatable': 0},
    });
    final fallback = LocalPostRepository(
      isDevMode: false,
      initialPosts: [
        Post(
          id: 'cloud-own',
          authorName: 'Fellow Member',
          spaceKey: 'prayer',
          toneTag: '[Support]',
          content: 'Cloud reflection.',
          timestamp: DateTime.utc(2026, 11, 10, 3),
          reactions: const {},
        ),
      ],
    );
    final outbox = PendingPostOutbox(environment: 'dev', memory: {});
    final pendingDeletes = PendingDeleteStore(environment: 'dev', memory: {});
    final queued = Post(
      id: 'cloud-own',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: '[Support]',
      content: 'Cloud reflection.',
      timestamp: DateTime.utc(2026, 11, 10, 3),
      reactions: const {},
      publishStatus: PostPublishStatus.pending,
    );
    expect(await outbox.enqueue(queued), isTrue);
    expect(await outbox.ids(), {'cloud-own'});
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: fallback,
      outbox: outbox,
      pendingDeletes: pendingDeletes,
    );

    await repository.deletePost(postId: 'cloud-own');

    expect(fallback.findPost('cloud-own'), isNull);
    expect(await outbox.ids(), isEmpty);
    expect((await fs.collection('reflections_dev').doc('cloud-own').get()).exists, isFalse);
  });

  testWidgets('failed delete keeps the reflection and shows a retry message', (tester) async {
    final repository = _FailingDeleteRepository(
      initialPosts: [
        Post(
          id: 'own-fail',
          authorName: 'Fellowship Member',
          spaceKey: 'prayer',
          toneTag: 'Gentle',
          content: 'A quiet guest reflection.',
          timestamp: DateTime.utc(2026, 1, 1),
          reactions: const {},
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          postRepositoryProvider.overrideWithValue(repository),
          memberProfileProvider.overrideWith(_GuestProfile.new),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ReflectionCard(
              post: (await repository.getPosts(spaceKey: 'prayer')).single,
              isContrast: false,
              onAddReaction: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('delete_own_reflection_button_own-fail')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete_own_reflection_confirm_button')));
    await tester.pumpAndSettle();

    expect(find.text('A quiet guest reflection.'), findsOneWidget);
    expect(find.byKey(const Key('delete_own_reflection_failed_snackbar')), findsOneWidget);
  });

  test('unavailable outbox read does not overwrite the durable queue', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var available = true;
    final outbox = PendingPostOutbox(
      environment: 'dev',
      preferences: () async => available ? prefs : null,
    );
    final first = Post(
      id: 'pending-a',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Keep this queued.',
      timestamp: DateTime.utc(2026, 1, 4),
      reactions: const {},
    );
    final second = first.copyWith(id: 'pending-b', content: 'Keep this queued too.');
    expect(await outbox.enqueue(first), isTrue);
    expect(await outbox.enqueue(second), isTrue);

    available = false;
    expect(await outbox.remove('pending-a'), isFalse);
    expect(await outbox.readAllIfAvailable(), isNull);

    available = true;
    expect(await outbox.ids(), {'pending-a', 'pending-b'});
  });

  test('persistToggle keeps the initiating account scope across an adopt', () async {
    final store = SavedPostsStore(environment: 'dev');
    store.adoptAccount('uid-account-a');
    final post = Post(
      id: 'saved-a',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Account A bookmark.',
      timestamp: DateTime.utc(2026, 1, 5),
      reactions: const {},
      isSaved: true,
    );

    final write = store.persistToggle(
      postId: post.id,
      isSaved: true,
      allSavedIds: {post.id},
      savedPosts: [post],
      toggledPost: post,
    );
    store.adoptAccount('uid-account-b');
    await write;

    final prefs = await SharedPreferences.getInstance();
    final scopeA = localAccountScope(environment: 'dev', accountId: 'uid-account-a');
    final scopeB = localAccountScope(environment: 'dev', accountId: 'uid-account-b');
    expect(prefs.getStringList(savedPostIdsKeyForScope(scopeA)), ['saved-a']);
    expect(prefs.getStringList(savedPostIdsKeyForScope(scopeB)), isNull);
  });

  test('failed cloud delete restores the row, bookmark, and pending outbox entry', () async {
    final fs = _MockFirestore();
    final collection = _MockCollection();
    final doc = _MockDoc();
    when(() => fs.collection('reflections_dev')).thenReturn(collection);
    when(() => collection.doc('saved-pending')).thenReturn(doc);
    when(() => doc.delete())
        .thenThrow(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'));

    final post = Post(
      id: 'saved-pending',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Saved pending reflection.',
      timestamp: DateTime.utc(2026, 1, 6),
      reactions: const {},
      isSaved: true,
      publishStatus: PostPublishStatus.pending,
    );
    final store = SavedPostsStore(environment: 'dev');
    final fallback = LocalPostRepository(initialPosts: [post], savedPostsStore: store);
    final outbox = PendingPostOutbox(environment: 'dev', memory: {});
    expect(await outbox.enqueue(post), isTrue);
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: fallback,
      outbox: outbox,
    );

    await expectLater(repository.deletePost(postId: post.id), throwsA(isA<FirebaseException>()));
    expect(fallback.findPost(post.id)?.isSaved, isTrue);
    expect(fallback.isPostSaved(post.id), isTrue);
    expect(await fallback.getSavedPosts(), isNotEmpty);
    expect(await outbox.ids(), {post.id});
  });

  test('failed delete keeps a queued reflection when outbox restore is unavailable', () async {
    final fs = _MockFirestore();
    final collection = _MockCollection();
    final doc = _MockDoc();
    when(() => fs.collection('reflections_dev')).thenReturn(collection);
    when(() => collection.doc('pending-restore')).thenReturn(doc);
    when(() => doc.delete())
        .thenThrow(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'));

    final post = Post(
      id: 'pending-restore',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Pending restore reflection.',
      timestamp: DateTime.utc(2026, 1, 7),
      reactions: const {},
      publishStatus: PostPublishStatus.pending,
    );
    final fallback = LocalPostRepository(initialPosts: [post]);
    final outbox = _RestoreFailOutbox();
    final pendingDeletes = PendingDeleteStore(environment: 'dev', memory: {});
    expect(await outbox.enqueue(post), isTrue);
    outbox.failEnqueue = true;
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: fallback,
      outbox: outbox,
      pendingDeletes: pendingDeletes,
    );

    await expectLater(repository.deletePost(postId: post.id), throwsA(isA<FirebaseException>()));
    expect(fallback.findPost(post.id), isNotNull);
    expect(fallback.findPost(post.id)?.publishStatus, PostPublishStatus.pending);
    expect(await pendingDeletes.ids(), isEmpty);
    expect(await outbox.ids(), {post.id});

    final retry = AppwritePostRepository(
      isDevMode: true,
      customFirestore: FakeFirebaseFirestore(),
      fallback: LocalPostRepository(initialPosts: [fallback.findPost(post.id)!]),
      outbox: outbox,
      pendingDeletes: pendingDeletes,
    );
    final visible = await retry.getPosts(spaceKey: 'prayer');
    expect(visible.where((row) => row.id == post.id), isNotEmpty);
  });

  test('failed delete rollback stays in the originating account', () async {
    final fs = _MockFirestore();
    final collection = _MockCollection();
    final doc = _MockDoc();
    final deleteStarted = Completer<void>();
    final resumeDelete = Completer<void>();
    when(() => fs.collection('reflections_dev')).thenReturn(collection);
    when(() => collection.doc('saved-pending')).thenReturn(doc);
    when(() => doc.delete()).thenAnswer((_) async {
      if (!deleteStarted.isCompleted) deleteStarted.complete();
      await resumeDelete.future;
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    });

    final post = Post(
      id: 'saved-pending',
      authorName: 'Fellow Member',
      authorId: 'uid-account-a',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Saved pending reflection.',
      timestamp: DateTime.utc(2026, 1, 6),
      reactions: const {},
      isSaved: true,
      publishStatus: PostPublishStatus.pending,
    );
    final cloud = FakeFirebaseFirestore();
    final store = SavedPostsStore(environment: 'dev', customFirestore: cloud);
    store.adoptAccount('uid-account-a');
    await store.persistToggle(
      postId: post.id,
      isSaved: true,
      allSavedIds: {post.id},
      savedPosts: [post],
      toggledPost: post,
    );
    final fallback = LocalPostRepository(initialPosts: [post], savedPostsStore: store);
    final outbox = PendingPostOutbox(environment: 'dev', memory: {});
    final pendingDeletes = PendingDeleteStore(environment: 'dev', memory: {});
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: fallback,
      outbox: outbox,
      pendingDeletes: pendingDeletes,
    );
    await repository.adoptAccount('uid-account-a');
    expect(await outbox.enqueue(post), isTrue);

    final deletion = repository.deletePost(postId: post.id);
    await deleteStarted.future;
    await repository.adoptAccount('uid-account-b');
    resumeDelete.complete();
    await expectLater(deletion, throwsA(isA<FirebaseException>()));

    expect(await outbox.ids(), isEmpty);
    expect(fallback.findPost(post.id)?.authorId, isNot('uid-account-a'));
    outbox.adoptAccount('uid-account-a');
    expect(await outbox.ids(), {post.id});
    final prefs = await SharedPreferences.getInstance();
    final scopeA = localAccountScope(environment: 'dev', accountId: 'uid-account-a');
    final scopeB = localAccountScope(environment: 'dev', accountId: 'uid-account-b');
    expect(prefs.getStringList(savedPostIdsKeyForScope(scopeA)), contains(post.id));
    expect(prefs.getStringList(savedPostIdsKeyForScope(scopeB)) ?? const <String>[], isEmpty);
    final restoredCloud = await cloud
        .collection('users')
        .doc('uid-account-a')
        .collection('saved_posts')
        .doc(post.id)
        .get();
    expect(restoredCloud.exists, isTrue);
  });

  test('recreated cloud reflection stays hidden until compensating delete settles', () async {
    final fs = FakeFirebaseFirestore();
    final post = Post(
      id: 'flush-recreate',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: '[Support]',
      content: 'Deleted then recreated.',
      timestamp: DateTime.utc(2026, 1, 8),
      reactions: const {},
    );
    await fs.collection('reflections_dev').doc(post.id).set({
      'authorName': post.authorName,
      'spaceKey': post.spaceKey,
      'content': post.content,
      'createdAt': post.timestamp.toIso8601String(),
      'toneTag': post.toneTag,
      'reactions': {'relatable': 0},
    });
    final pendingDeletes = PendingDeleteStore(environment: 'dev', memory: {});
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: LocalPostRepository(isDevMode: false, initialPosts: [post]),
      outbox: PendingPostOutbox(environment: 'dev', memory: {}),
      pendingDeletes: pendingDeletes,
    );

    await repository.deletePost(postId: post.id);
    await fs.collection('reflections_dev').doc(post.id).set({
      'authorName': post.authorName,
      'spaceKey': post.spaceKey,
      'content': post.content,
      'createdAt': post.timestamp.toIso8601String(),
      'toneTag': post.toneTag,
      'reactions': {'relatable': 0},
    });

    final visible = await repository.getPosts(spaceKey: 'prayer');
    expect(visible.where((row) => row.id == post.id), isEmpty);
    await _waitUntil(
      () async => !(await fs.collection('reflections_dev').doc(post.id).get()).exists,
    );
    expect((await fs.collection('reflections_dev').doc(post.id).get()).exists, isFalse);
  });

  test('failed compensating delete keeps retry state and hides the cloud row', () async {
    final fs = _MockFirestore();
    final collection = _MockCollection();
    final doc = _MockDoc();
    when(() => fs.collection('reflections_dev')).thenReturn(collection);
    when(() => collection.doc('retry-hide')).thenReturn(doc);
    when(() => doc.delete()).thenAnswer((_) async {});

    final post = Post(
      id: 'retry-hide',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: '[Support]',
      content: 'Hide until cloud delete settles.',
      timestamp: DateTime.utc(2026, 1, 9),
      reactions: const {},
    );
    final pendingDeletes = PendingDeleteStore(environment: 'dev', memory: {});
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: LocalPostRepository(isDevMode: false, initialPosts: [post]),
      outbox: PendingPostOutbox(environment: 'dev', memory: {}),
      pendingDeletes: pendingDeletes,
    );

    await repository.deletePost(postId: post.id);
    expect(await pendingDeletes.ids(), contains(post.id));

    final query = _MockQuery();
    final snapshot = _MockQuerySnapshot();
    final cloudDoc = _MockQueryDoc();
    when(() => doc.delete())
        .thenThrow(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'));
    when(() => collection.where('spaceKey', isEqualTo: 'prayer')).thenReturn(query);
    when(() => query.get()).thenAnswer((_) async => snapshot);
    when(() => snapshot.docs).thenReturn([cloudDoc]);
    when(() => cloudDoc.id).thenReturn(post.id);
    when(() => cloudDoc.data()).thenReturn({
      'authorName': post.authorName,
      'spaceKey': post.spaceKey,
      'content': post.content,
      'createdAt': post.timestamp.toIso8601String(),
      'toneTag': post.toneTag,
      'reactions': {'relatable': 0},
    });

    final visible = await repository.getPosts(spaceKey: 'prayer');
    verify(() => query.get()).called(greaterThan(0));
    expect(visible.where((row) => row.id == post.id), isEmpty);
    expect(await pendingDeletes.ids(), contains(post.id));
  });

  test('queued outbox writes keep the account active when enqueue was called', () async {
    final gate = Completer<void>();
    final outbox = PendingPostOutbox(
      environment: 'dev',
      preferences: () async {
        await gate.future;
        return SharedPreferences.getInstance();
      },
    );
    outbox.adoptAccount('uid-account-a');
    final post = Post(
      id: 'queued-a',
      authorName: 'Fellow Member',
      authorId: 'uid-account-a',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Queued before the account switch.',
      timestamp: DateTime.utc(2026, 1, 11),
      reactions: const {},
    );

    final write = outbox.enqueue(post);
    outbox.adoptAccount('uid-account-b');
    gate.complete();
    expect(await write, isTrue);

    expect(await outbox.ids(), isEmpty);
    outbox.adoptAccount('uid-account-a');
    expect(await outbox.ids(), {post.id});
  });

  test('queued delete markers keep the account active when add was called', () async {
    final gate = Completer<void>();
    final pendingDeletes = PendingDeleteStore(
      environment: 'dev',
      preferences: () async {
        await gate.future;
        return SharedPreferences.getInstance();
      },
    );
    pendingDeletes.adoptAccount('uid-account-a');

    final write = pendingDeletes.add('deleted-a');
    pendingDeletes.adoptAccount('uid-account-b');
    gate.complete();
    expect(await write, isTrue);

    expect(await pendingDeletes.ids(), isEmpty);
    pendingDeletes.adoptAccount('uid-account-a');
    expect(await pendingDeletes.ids(), {'deleted-a'});
  });

  test('another space snapshot does not retire a pending delete', () async {
    final fs = _MockFirestore();
    final collection = _MockCollection();
    final doc = _MockDoc();
    final query = _MockQuery();
    final snapshot = _MockQuerySnapshot();
    final docSnapshot = _MockDocSnapshot();
    when(() => fs.collection('reflections_dev')).thenReturn(collection);
    when(() => collection.doc('prayer-delete')).thenReturn(doc);
    when(() => collection.where('spaceKey', isEqualTo: 'general_chat')).thenReturn(query);
    when(() => query.get()).thenAnswer((_) async => snapshot);
    when(() => snapshot.docs).thenReturn(const []);
    when(() => doc.delete())
        .thenThrow(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'));
    when(() => doc.get(any())).thenAnswer((_) async => docSnapshot);
    when(() => docSnapshot.exists).thenReturn(true);

    final post = Post(
      id: 'prayer-delete',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: '[Support]',
      content: 'Keep this delete marker.',
      timestamp: DateTime.utc(2026, 1, 12),
      reactions: const {},
    );
    final pendingDeletes = PendingDeleteStore(environment: 'dev', memory: {});
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: LocalPostRepository(isDevMode: false, initialPosts: [post]),
      outbox: PendingPostOutbox(environment: 'dev', memory: {}),
      pendingDeletes: pendingDeletes,
    );

    await pendingDeletes.add(post.id);
    await repository.getPosts(spaceKey: 'general_chat');
    expect(await pendingDeletes.ids(), contains(post.id));
  });

  test('failed delete cancel keeps the restored publication deleted', () async {
    final fs = _MockFirestore();
    final collection = _MockCollection();
    final doc = _MockDoc();
    when(() => fs.collection('reflections_dev')).thenReturn(collection);
    when(() => collection.doc('cancel-fail')).thenReturn(doc);
    when(() => doc.delete())
        .thenThrow(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'));

    final post = Post(
      id: 'cancel-fail',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Do not restore while the marker remains.',
      timestamp: DateTime.utc(2026, 1, 13),
      reactions: const {},
      publishStatus: PostPublishStatus.pending,
    );
    final fallback = LocalPostRepository(isDevMode: false, initialPosts: [post]);
    final outbox = PendingPostOutbox(environment: 'dev', memory: {});
    final pendingDeletes = _CancelFailDeleteStore();
    expect(await outbox.enqueue(post), isTrue);
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: fallback,
      outbox: outbox,
      pendingDeletes: pendingDeletes,
    );
    pendingDeletes.failRemove = true;

    await expectLater(
      repository.deletePost(postId: post.id),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'Could not cancel the pending reflection delete.',
        ),
      ),
    );
    expect(fallback.findPost(post.id), isNull);
    expect(await outbox.ids(), {post.id});
    expect(await pendingDeletes.ids(), contains(post.id));
  });

  test('stale delete retry does not hide the next account bookmark', () async {
    final fs = _MockFirestore();
    final collection = _MockCollection();
    final doc = _MockDoc();
    final retryStarted = Completer<void>();
    final resumeRetry = Completer<void>();
    when(() => fs.collection('reflections_dev')).thenReturn(collection);
    when(() => collection.doc('shared-id')).thenReturn(doc);
    when(() => doc.delete()).thenAnswer((_) async {});

    final post = Post(
      id: 'shared-id',
      authorName: 'Fellow Member',
      authorId: 'uid-account-a',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Account A reflection.',
      timestamp: DateTime.utc(2026, 1, 14),
      reactions: const {},
      isSaved: true,
    );
    final other = post.copyWith(
      authorId: 'uid-account-b',
      authorName: 'Sarah K.',
      content: 'Account B bookmark.',
    );
    final store = SavedPostsStore(environment: 'dev');
    store.adoptAccount('uid-account-b');
    await store.persistToggle(
      postId: other.id,
      isSaved: true,
      allSavedIds: {other.id},
      savedPosts: [other],
      toggledPost: other,
    );
    final fallback = LocalPostRepository(initialPosts: [post], savedPostsStore: store);
    final pendingDeletes = PendingDeleteStore(environment: 'dev', memory: {});
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: fallback,
      outbox: PendingPostOutbox(environment: 'dev', memory: {}),
      pendingDeletes: pendingDeletes,
    );
    await repository.adoptAccount('uid-account-a');
    await repository.deletePost(postId: post.id);
    expect(await pendingDeletes.ids(), contains(post.id));

    when(() => doc.delete()).thenAnswer((_) async {
      if (!retryStarted.isCompleted) retryStarted.complete();
      await resumeRetry.future;
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    });
    when(() => doc.get(any()))
        .thenThrow(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'));
    when(() => collection.where('spaceKey', isEqualTo: 'prayer'))
        .thenThrow(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'));

    final retry = repository.getPosts(spaceKey: 'prayer');
    await retryStarted.future;
    await repository.adoptAccount('uid-account-b');
    resumeRetry.complete();
    await retry;

    pendingDeletes.adoptAccount('uid-account-b');
    expect(await pendingDeletes.ids(), isEmpty);
    expect(fallback.isPostSaved(other.id), isTrue);
  });

  test('concurrent outbox writes keep both pending reflections', () async {
    final outbox = PendingPostOutbox(environment: 'dev', memory: {});
    final first = Post(
      id: 'pending-a',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'First queued.',
      timestamp: DateTime.utc(2026, 1, 4),
      reactions: const {},
    );
    final second = first.copyWith(id: 'pending-b', content: 'Second queued.');
    await Future.wait([outbox.enqueue(first), outbox.enqueue(second)]);
    expect(await outbox.ids(), {'pending-a', 'pending-b'});
  });

  test('local email author can delete their own reflection', () async {
    final post = Post(
      id: 'local-author',
      authorName: 'Fellow Member',
      authorId: 'user-member-example-com',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Local session reflection.',
      timestamp: DateTime.utc(2026, 1, 15),
      reactions: const {},
    );
    final fallback = LocalPostRepository(isDevMode: false, initialPosts: [post]);
    final repository = AppwritePostRepository(
      isDevMode: true,
      fallback: fallback,
      outbox: PendingPostOutbox(environment: 'dev', memory: {}),
      pendingDeletes: PendingDeleteStore(environment: 'dev', memory: {}),
    );
    await repository.adoptAccount('user-member-example-com');

    await repository.deletePost(postId: post.id);
    expect(fallback.findPost(post.id), isNull);
  });

  test('reload after rollback does not hide a restored reflection', () async {
    final fs = _MockFirestore();
    final collection = _MockCollection();
    final doc = _MockDoc();
    final deleteStarted = Completer<void>();
    final resumeDelete = Completer<void>();
    when(() => fs.collection('reflections_dev')).thenReturn(collection);
    when(() => collection.doc('rollback-reload')).thenReturn(doc);
    when(() => doc.delete()).thenAnswer((_) async {
      if (!deleteStarted.isCompleted) deleteStarted.complete();
      await resumeDelete.future;
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    });
    when(() => collection.where('spaceKey', isEqualTo: 'prayer'))
        .thenThrow(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'));

    final post = Post(
      id: 'rollback-reload',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Restore after a failed delete.',
      timestamp: DateTime.utc(2026, 1, 16),
      reactions: const {},
    );
    final fallback = LocalPostRepository(isDevMode: false, initialPosts: [post]);
    final pendingDeletes = _GatedDeleteStore();
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: fallback,
      outbox: PendingPostOutbox(environment: 'dev', memory: {}),
      pendingDeletes: pendingDeletes,
    );

    final deletion = repository.deletePost(postId: post.id);
    await deleteStarted.future;
    final gate = Completer<void>();
    final entered = Completer<void>();
    pendingDeletes.readGate = gate;
    pendingDeletes.readEntered = entered;
    final reload = repository.getPosts(spaceKey: 'prayer');
    await entered.future;
    resumeDelete.complete();
    await Future<void>.delayed(Duration.zero);
    pendingDeletes.readGate = null;
    gate.complete();
    await expectLater(deletion, throwsA(isA<FirebaseException>()));
    await reload;

    expect(fallback.findPost(post.id), isNotNull);
    expect(await pendingDeletes.ids(), isEmpty);
    final visible = await repository.getPosts(spaceKey: 'prayer');
    expect(visible.where((row) => row.id == post.id), isNotEmpty);
  });

  test('deletePost refuses another member\'s authored reflection', () async {
    final post = Post(
      id: 'someone-else',
      authorName: 'David M.',
      authorId: 'uid-account-b',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Not yours.',
      timestamp: DateTime.utc(2026, 1, 10),
      reactions: const {},
    );
    final fallback = LocalPostRepository(isDevMode: false, initialPosts: [post]);
    final repository = AppwritePostRepository(
      isDevMode: true,
      fallback: fallback,
      outbox: PendingPostOutbox(environment: 'dev', memory: {}),
      pendingDeletes: PendingDeleteStore(environment: 'dev', memory: {}),
    );
    await repository.adoptAccount('uid-account-a');

    await expectLater(
      repository.deletePost(postId: post.id),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'Only the author can delete this reflection.',
        ),
      ),
    );
    expect(fallback.findPost(post.id), isNotNull);
  });

  test('unavailable outbox read does not retire a delete marker', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var available = true;
    final outbox = PendingPostOutbox(
      environment: 'dev',
      preferences: () async => available ? prefs : null,
    );
    final pendingDeletes = PendingDeleteStore(environment: 'dev', memory: {});
    final post = Post(
      id: 'queued-delete',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Keep the marker while the queue is unreadable.',
      timestamp: DateTime.utc(2026, 1, 17),
      reactions: const {},
      publishStatus: PostPublishStatus.pending,
    );
    expect(await outbox.enqueue(post), isTrue);
    expect(await pendingDeletes.add(post.id), isTrue);
    final fs = FakeFirebaseFirestore();
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: LocalPostRepository(isDevMode: false),
      outbox: outbox,
      pendingDeletes: pendingDeletes,
    );

    available = false;
    await repository.getPosts(spaceKey: 'prayer');
    expect(await pendingDeletes.ids(), contains(post.id));

    available = true;
    expect(await outbox.ids(), {post.id});
    final visible = await repository.getPosts(spaceKey: 'prayer');
    expect(visible.where((row) => row.id == post.id), isEmpty);
    await _waitUntil(
      () async => !(await fs.collection('reflections_dev').doc(post.id).get()).exists,
    );
    expect((await fs.collection('reflections_dev').doc(post.id).get()).exists, isFalse);
  });

  test('deletePost refuses another member when the row is only in the cloud', () async {
    final fs = FakeFirebaseFirestore();
    await fs.collection('reflections_dev').doc('cloud-other').set({
      'authorName': 'David M.',
      'authorId': 'uid-account-b',
      'spaceKey': 'prayer',
      'content': 'Not yours.',
      'createdAt': '2026-01-18T00:00:00.000Z',
      'toneTag': 'Gentle',
      'reactions': {'relatable': 0},
    });
    final fallback = LocalPostRepository(isDevMode: false);
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: fallback,
      outbox: PendingPostOutbox(environment: 'dev', memory: {}),
      pendingDeletes: PendingDeleteStore(environment: 'dev', memory: {}),
    );
    await repository.adoptAccount('uid-account-a');

    await expectLater(
      repository.deletePost(postId: 'cloud-other'),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'Only the author can delete this reflection.',
        ),
      ),
    );
    expect((await fs.collection('reflections_dev').doc('cloud-other').get()).exists, isTrue);
  });

  test('configured mirror copy is removed with the Firestore reflection', () async {
    final fs = FakeFirebaseFirestore();
    final post = Post(
      id: 'mirror-own',
      authorName: 'Fellow Member',
      authorId: 'uid-account-a',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Remove the spare copy too.',
      timestamp: DateTime.utc(2026, 1, 19),
      reactions: const {},
    );
    await fs.collection('reflections_dev').doc(post.id).set({
      'authorName': post.authorName,
      'authorId': post.authorId,
      'spaceKey': post.spaceKey,
      'content': post.content,
      'createdAt': post.timestamp.toIso8601String(),
      'toneTag': post.toneTag,
      'reactions': {'relatable': 0},
    });
    final mirror = _MemoryMirror()..posts[post.id] = post;
    final fallback = LocalPostRepository(isDevMode: false, initialPosts: [post]);
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: fallback,
      mirror: mirror,
      outbox: PendingPostOutbox(environment: 'dev', memory: {}),
      pendingDeletes: PendingDeleteStore(environment: 'dev', memory: {}),
    );
    await repository.adoptAccount('uid-account-a');

    await repository.deletePost(postId: post.id);

    expect(fallback.findPost(post.id), isNull);
    expect((await fs.collection('reflections_dev').doc(post.id).get()).exists, isFalse);
    expect(mirror.posts.containsKey(post.id), isFalse);
  });

  test('createPost does not restore a reflection deleted while publishing', () async {
    final fs = _MockFirestore();
    final collection = _MockCollection();
    final doc = _MockDoc();
    final query = _MockQuery();
    final snapshot = _MockQuerySnapshot();
    final setStarted = Completer<void>();
    final resumeSet = Completer<void>();
    when(() => fs.collection('reflections_dev')).thenReturn(collection);
    when(() => collection.doc('publish-delete')).thenReturn(doc);
    when(() => collection.where('spaceKey', isEqualTo: 'prayer')).thenReturn(query);
    when(() => query.get()).thenAnswer((_) async => snapshot);
    when(() => snapshot.docs).thenReturn(const []);
    var cloudExists = false;
    when(() => doc.get(any())).thenAnswer((_) async {
      final snap = _MockDocSnapshot();
      when(() => snap.exists).thenReturn(cloudExists);
      return snap;
    });
    when(() => doc.set(any())).thenAnswer((_) async {
      if (!setStarted.isCompleted) setStarted.complete();
      await resumeSet.future;
      cloudExists = true;
    });
    when(() => doc.delete()).thenAnswer((_) async {
      cloudExists = false;
    });

    final post = Post(
      id: 'publish-delete',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Delete while the publish is in flight.',
      timestamp: DateTime.utc(2026, 1, 20),
      reactions: const {},
    );
    final fallback = LocalPostRepository(isDevMode: false);
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: fallback,
      outbox: PendingPostOutbox(environment: 'dev', memory: {}),
      pendingDeletes: PendingDeleteStore(environment: 'dev', memory: {}),
    );

    final publishing = repository.createPost(post);
    await setStarted.future;
    await repository.deletePost(postId: post.id);
    resumeSet.complete();
    await publishing;

    expect(fallback.findPost(post.id), isNull);
    expect(cloudExists, isFalse);
    verify(() => doc.delete()).called(greaterThan(0));
  });

  test('an older flush does not republish a reflection after its delete settles', () async {
    final fs = _MockFirestore();
    final collection = _MockCollection();
    final doc = _MockDoc();
    final query = _MockQuery();
    final snapshot = _MockQuerySnapshot();
    final setStarted = Completer<void>();
    final resumeSet = Completer<void>();
    when(() => fs.collection('reflections_dev')).thenReturn(collection);
    when(() => collection.doc('flush-delete')).thenReturn(doc);
    when(() => collection.where('spaceKey', isEqualTo: 'prayer')).thenReturn(query);
    when(() => query.get()).thenAnswer((_) async => snapshot);
    when(() => snapshot.docs).thenReturn(const []);
    var cloudExists = false;
    when(() => doc.get(any())).thenAnswer((_) async {
      final snap = _MockDocSnapshot();
      when(() => snap.exists).thenReturn(cloudExists);
      return snap;
    });
    when(() => doc.set(any())).thenAnswer((_) async {
      if (!setStarted.isCompleted) setStarted.complete();
      await resumeSet.future;
      cloudExists = true;
    });
    when(() => doc.delete()).thenAnswer((_) async {
      cloudExists = false;
    });

    final post = Post(
      id: 'flush-delete',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Do not republish after delete.',
      timestamp: DateTime.utc(2026, 1, 21),
      reactions: const {},
      publishStatus: PostPublishStatus.pending,
    );
    final outbox = PendingPostOutbox(environment: 'dev', memory: {});
    final pendingDeletes = PendingDeleteStore(environment: 'dev', memory: {});
    expect(await outbox.enqueue(post), isTrue);
    final fallback = LocalPostRepository(isDevMode: false, initialPosts: [post]);
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: fallback,
      outbox: outbox,
      pendingDeletes: pendingDeletes,
    );

    final loading = repository.getPosts(spaceKey: 'prayer');
    await setStarted.future;
    await repository.deletePost(postId: post.id);
    await repository.getPosts(spaceKey: 'prayer');
    resumeSet.complete();
    final visible = await loading;

    expect(visible.where((row) => row.id == post.id), isEmpty);
    expect(fallback.findPost(post.id), isNull);
    expect(await outbox.ids(), isEmpty);
    expect(cloudExists, isFalse);
  });

  test('local-session author id can delete its own reflection', () async {
    final post = Post(
      id: 'local-own',
      authorName: 'Fellow Member',
      authorId: 'user-fellow-example-com',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'My local reflection.',
      timestamp: DateTime.utc(2026, 1, 22),
      reactions: const {},
    );
    final fallback = LocalPostRepository(isDevMode: false, initialPosts: [post]);
    final repository = AppwritePostRepository(
      isDevMode: true,
      fallback: fallback,
      outbox: PendingPostOutbox(environment: 'dev', memory: {}),
      pendingDeletes: PendingDeleteStore(environment: 'dev', memory: {}),
    );
    await repository.adoptAccount('user-fellow-example-com');

    await repository.deletePost(postId: post.id);
    expect(fallback.findPost(post.id), isNull);
  });

  test('local-session account cannot delete another local author', () async {
    final post = Post(
      id: 'local-other',
      authorName: 'David M.',
      authorId: 'user-david-example-com',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Not yours.',
      timestamp: DateTime.utc(2026, 1, 22),
      reactions: const {},
    );
    final fallback = LocalPostRepository(isDevMode: false, initialPosts: [post]);
    final repository = AppwritePostRepository(
      isDevMode: true,
      fallback: fallback,
      outbox: PendingPostOutbox(environment: 'dev', memory: {}),
      pendingDeletes: PendingDeleteStore(environment: 'dev', memory: {}),
    );
    await repository.adoptAccount('user-fellow-example-com');

    await expectLater(
      repository.deletePost(postId: post.id),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'Only the author can delete this reflection.',
        ),
      ),
    );
    expect(fallback.findPost(post.id), isNotNull);
  });

  test('unavailable outbox still shows a successful cloud read', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var available = true;
    final outbox = PendingPostOutbox(
      environment: 'dev',
      preferences: () async => available ? prefs : null,
    );
    final fs = FakeFirebaseFirestore();
    await fs.collection('reflections_dev').doc('cloud-visible').set({
      'authorName': 'Fellow Member',
      'spaceKey': 'prayer',
      'content': 'Still visible while the queue is unreadable.',
      'createdAt': '2026-01-23T00:00:00.000Z',
      'toneTag': 'Gentle',
      'reactions': <String, int>{},
    });
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: LocalPostRepository(isDevMode: false),
      outbox: outbox,
      pendingDeletes: PendingDeleteStore(environment: 'dev', memory: {}),
    );

    available = false;
    final visible = await repository.getPosts(spaceKey: 'prayer');
    expect(visible.map((row) => row.id), contains('cloud-visible'));
  });

  test('unreadable delete store does not publish a queued reflection', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var deletesAvailable = true;
    final pendingDeletes = PendingDeleteStore(
      environment: 'dev',
      preferences: () async => deletesAvailable ? prefs : null,
    );
    final outbox = PendingPostOutbox(environment: 'dev', memory: {});
    final post = Post(
      id: 'unknown-cancel',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Do not publish while cancellation is unknown.',
      timestamp: DateTime.utc(2026, 1, 23),
      reactions: const {},
      publishStatus: PostPublishStatus.pending,
    );
    expect(await pendingDeletes.add(post.id), isTrue);
    expect(await outbox.enqueue(post), isTrue);
    final fs = FakeFirebaseFirestore();
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: LocalPostRepository(isDevMode: false, initialPosts: [post]),
      outbox: outbox,
      pendingDeletes: pendingDeletes,
    );

    deletesAvailable = false;
    await repository.getPosts(spaceKey: 'prayer');
    expect((await fs.collection('reflections_dev').doc(post.id).get()).exists, isFalse);
    expect(await outbox.ids(), {post.id});
  });

  test('account switch during local pending recovery stays on the captured outbox', () async {
    final outbox = _OneShotGateOutbox();
    final fallback = LocalPostRepository(isDevMode: false);
    final repository = AppwritePostRepository(
      isDevMode: true,
      fallback: fallback,
      outbox: outbox,
      pendingDeletes: PendingDeleteStore(environment: 'dev', memory: {}),
    );
    await repository.adoptAccount('uid-account-a');
    outbox.arm();

    final loading = repository.getPosts(spaceKey: 'prayer');
    await outbox.entered.future;
    await repository.adoptAccount('uid-account-b');
    fallback.upsertLocal(
      Post(
        id: 'b-pending',
        authorName: 'David M.',
        authorId: 'uid-account-b',
        spaceKey: 'prayer',
        toneTag: 'Gentle',
        content: 'Belongs to the second account.',
        timestamp: DateTime.utc(2026, 1, 24),
        reactions: const {},
        publishStatus: PostPublishStatus.pending,
      ),
    );
    outbox.release();
    await loading;

    expect(await outbox.readAll(storageKey: outbox.storageKeyFor('uid-account-a')), isEmpty);
    expect(
      (await outbox.readAll(storageKey: outbox.storageKeyFor('uid-account-b')))
          .map((row) => row.id),
      isNot(contains('b-pending')),
    );
  });

  test('an older read cannot restore a reflection after its delete settles', () async {
    final fs = FakeFirebaseFirestore();
    final post = Post(
      id: 'stale-read',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Do not restore after prune.',
      timestamp: DateTime.utc(2026, 1, 25),
      reactions: const {},
    );
    await fs.collection('reflections_dev').doc(post.id).set({
      'authorName': post.authorName,
      'spaceKey': post.spaceKey,
      'content': post.content,
      'createdAt': post.timestamp.toUtc().toIso8601String(),
      'toneTag': post.toneTag,
      'reactions': <String, int>{},
    });
    final mirror = _GatedListMirror()..posts[post.id] = post;
    final fallback = LocalPostRepository(isDevMode: false, initialPosts: [post]);
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: fallback,
      mirror: mirror,
      outbox: PendingPostOutbox(environment: 'dev', memory: {}),
      pendingDeletes: PendingDeleteStore(environment: 'dev', memory: {}),
    );

    mirror.arm();
    final stale = repository.getPosts(spaceKey: 'prayer');
    await mirror.entered.future;
    await repository.deletePost(postId: post.id);
    await repository.getPosts(spaceKey: 'prayer');
    mirror.release();
    final visible = await stale;

    expect(visible.where((row) => row.id == post.id), isEmpty);
    expect(fallback.findPost(post.id), isNull);
  });

  test('a failed retry does not revive a delete after rollback', () async {
    final fs = _MockFirestore();
    final collection = _MockCollection();
    final doc = _MockDoc();
    final query = _MockQuery();
    final snapshot = _MockQuerySnapshot();
    final deleteStarted = Completer<void>();
    final retryStarted = Completer<void>();
    final resumeDelete = Completer<void>();
    final resumeRetry = Completer<void>();
    var deleteCalls = 0;
    when(() => fs.collection('reflections_dev')).thenReturn(collection);
    when(() => collection.doc('retry-rollback')).thenReturn(doc);
    when(() => collection.where('spaceKey', isEqualTo: 'prayer')).thenReturn(query);
    final cloudDoc = _MockQueryDoc();
    when(() => query.get()).thenAnswer((_) async => snapshot);
    when(() => snapshot.docs).thenReturn([cloudDoc]);
    when(() => cloudDoc.id).thenReturn('retry-rollback');
    when(() => cloudDoc.data()).thenReturn({
      'authorName': 'Fellow Member',
      'spaceKey': 'prayer',
      'content': 'Keep the restored reflection.',
      'createdAt': '2026-01-26T00:00:00.000Z',
      'toneTag': 'Gentle',
      'reactions': <String, int>{},
    });
    when(() => doc.delete()).thenAnswer((_) async {
      deleteCalls++;
      if (deleteCalls == 1) {
        if (!deleteStarted.isCompleted) deleteStarted.complete();
        await resumeDelete.future;
        throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
      }
      if (!retryStarted.isCompleted) retryStarted.complete();
      await resumeRetry.future;
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    });

    final post = Post(
      id: 'retry-rollback',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Keep the restored reflection.',
      timestamp: DateTime.utc(2026, 1, 26),
      reactions: const {},
    );
    final fallback = LocalPostRepository(isDevMode: false, initialPosts: [post]);
    final pendingDeletes = PendingDeleteStore(environment: 'dev', memory: {});
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: fallback,
      outbox: PendingPostOutbox(environment: 'dev', memory: {}),
      pendingDeletes: pendingDeletes,
    );

    final deletion = repository.deletePost(postId: post.id);
    await deleteStarted.future;
    final loading = repository.getPosts(spaceKey: 'prayer');
    await retryStarted.future;
    resumeDelete.complete();
    await expectLater(deletion, throwsA(isA<FirebaseException>()));
    resumeRetry.complete();
    await loading;

    expect(await pendingDeletes.ids(), isEmpty);
    expect(fallback.findPost(post.id)?.id, post.id);
  });

  test('a partial mirror delete keeps the marker and does not restore locally', () async {
    final fs = FakeFirebaseFirestore();
    final post = Post(
      id: 'partial-mirror',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Firestore delete succeeded.',
      timestamp: DateTime.utc(2026, 1, 27),
      reactions: const {},
    );
    await fs.collection('reflections_dev').doc(post.id).set({
      'authorName': post.authorName,
      'spaceKey': post.spaceKey,
      'content': post.content,
      'createdAt': post.timestamp.toUtc().toIso8601String(),
      'toneTag': post.toneTag,
      'reactions': <String, int>{},
    });
    final mirror = _FailingDeleteMirror()..posts[post.id] = post;
    final fallback = LocalPostRepository(isDevMode: false, initialPosts: [post]);
    final pendingDeletes = PendingDeleteStore(environment: 'dev', memory: {});
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: fallback,
      mirror: mirror,
      outbox: PendingPostOutbox(environment: 'dev', memory: {}),
      pendingDeletes: pendingDeletes,
    );

    await repository.deletePost(postId: post.id);

    expect(fallback.findPost(post.id), isNull);
    expect((await fs.collection('reflections_dev').doc(post.id).get()).exists, isFalse);
    expect(await pendingDeletes.ids(), contains(post.id));
  });

  testWidgets('failed delete still reports after the card unmounts', (tester) async {
    final repository = _UnmountingFailRepository(
      initialPosts: [
        Post(
          id: 'own-unmount',
          authorName: 'Fellowship Member',
          spaceKey: 'prayer',
          toneTag: 'Gentle',
          content: 'A quiet guest reflection.',
          timestamp: DateTime.utc(2026, 1, 1),
          reactions: const {},
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          postRepositoryProvider.overrideWithValue(repository),
          memberProfileProvider.overrideWith(_GuestProfile.new),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: StreamBuilder<List<Post>>(
              stream: repository.watchPosts(spaceKey: 'prayer'),
              builder: (context, snapshot) {
                final posts = snapshot.data ?? const <Post>[];
                if (posts.isEmpty) return const SizedBox.shrink();
                return ReflectionCard(post: posts.single, isContrast: false, onAddReaction: (_) {});
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('delete_own_reflection_button_own-unmount')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete_own_reflection_confirm_button')));
    await tester.pump();
    await repository.removed.future;
    await tester.pump();

    expect(find.byKey(const Key('delete_own_reflection_button_own-unmount')), findsNothing);
    expect(find.byKey(const Key('delete_own_reflection_failed_snackbar')), findsNothing);

    repository.fail.complete();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('delete_own_reflection_failed_snackbar')), findsOneWidget);
  });

  test('a delete timeout keeps the local deletion instead of rolling back', () async {
    final fs = _MockFirestore();
    final collection = _MockCollection();
    final doc = _MockDoc();
    when(() => fs.collection('reflections_dev')).thenReturn(collection);
    when(() => collection.doc('timeout-own')).thenReturn(doc);
    when(() => doc.delete()).thenThrow(TimeoutException('cloud delete still running'));

    final post = Post(
      id: 'timeout-own',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Keep this deleted after a timeout.',
      timestamp: DateTime.utc(2026, 1, 29),
      reactions: const {},
    );
    final fallback = LocalPostRepository(isDevMode: false, initialPosts: [post]);
    final pendingDeletes = PendingDeleteStore(environment: 'dev', memory: {});
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: fallback,
      outbox: PendingPostOutbox(environment: 'dev', memory: {}),
      pendingDeletes: pendingDeletes,
    );

    await repository.deletePost(postId: post.id);

    expect(fallback.findPost(post.id), isNull);
    expect(await pendingDeletes.ids(), contains(post.id));
  });

  test('a missing cloud reflection can still cancel an unpublished queue row', () async {
    final fs = _MockFirestore();
    final collection = _MockCollection();
    final doc = _MockDoc();
    final missing = _MockDocSnapshot();
    when(() => fs.collection('reflections_dev')).thenReturn(collection);
    when(() => collection.doc('queued-missing')).thenReturn(doc);
    when(() => doc.delete())
        .thenThrow(FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'));
    when(() => doc.get(any())).thenAnswer((_) async => missing);
    when(() => missing.exists).thenReturn(false);

    final post = Post(
      id: 'queued-missing',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Never reached the cloud.',
      timestamp: DateTime.utc(2026, 1, 30),
      reactions: const {},
      publishStatus: PostPublishStatus.pending,
    );
    final fallback = LocalPostRepository(isDevMode: false, initialPosts: [post]);
    final outbox = PendingPostOutbox(environment: 'dev', memory: {});
    expect(await outbox.enqueue(post), isTrue);
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: fallback,
      outbox: outbox,
      pendingDeletes: PendingDeleteStore(environment: 'dev', memory: {}),
    );

    await repository.deletePost(postId: post.id);

    expect(fallback.findPost(post.id), isNull);
    expect(await outbox.ids(), isEmpty);
  });

  test('a late mirror write cannot recreate a reflection deleted after timeout', () async {
    final fs = FakeFirebaseFirestore();
    final post = Post(
      id: 'late-mirror',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Do not recreate this mirror row.',
      timestamp: DateTime.utc(2026, 1, 31),
      reactions: const {},
    );
    final mirror = _GatedUpsertMirror();
    final fallback = LocalPostRepository(isDevMode: false);
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: fallback,
      mirror: mirror,
      outbox: PendingPostOutbox(environment: 'dev', memory: {}),
      pendingDeletes: PendingDeleteStore(environment: 'dev', memory: {}),
    );

    final publishing = repository.createPost(post);
    await mirror.entered.future;
    await publishing;
    await repository.deletePost(postId: post.id);
    expect(mirror.posts.containsKey(post.id), isFalse);

    mirror.release();
    await mirror.settled.future;
    for (var i = 0; i < 20 && mirror.posts.containsKey(post.id); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    expect(fallback.findPost(post.id), isNull);
    expect(mirror.posts.containsKey(post.id), isFalse);
    expect((await fs.collection('reflections_dev').doc(post.id).get()).exists, isFalse);
  });

  test('a late cloud write after an account switch still honors the originating delete', () async {
    final fs = _MockFirestore();
    final collection = _MockCollection();
    final doc = _MockDoc();
    final setStarted = Completer<void>();
    final resumeSet = Completer<void>();
    var cloudExists = false;
    when(() => fs.collection('reflections_dev')).thenReturn(collection);
    when(() => collection.doc('late-switch')).thenReturn(doc);
    when(() => doc.set(any())).thenAnswer((_) async {
      if (!setStarted.isCompleted) setStarted.complete();
      await resumeSet.future;
      cloudExists = true;
    });
    when(() => doc.delete()).thenAnswer((_) async {
      cloudExists = false;
    });
    when(() => doc.get(any())).thenAnswer((_) async {
      final snapshot = _MockDocSnapshot();
      when(() => snapshot.exists).thenReturn(cloudExists);
      return snapshot;
    });

    final post = Post(
      id: 'late-switch',
      authorName: 'Fellow Member',
      authorId: 'uid-account-a',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Do not recreate this after the account switch.',
      timestamp: DateTime.utc(2026, 2, 2),
      reactions: const {},
    );
    final pendingDeletes = PendingDeleteStore(environment: 'dev', memory: {});
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: LocalPostRepository(isDevMode: false),
      outbox: PendingPostOutbox(environment: 'dev', memory: {}),
      pendingDeletes: pendingDeletes,
    );
    await repository.adoptAccount('uid-account-a');

    final publishing = repository.createPost(post);
    await setStarted.future;
    await publishing;
    await repository.deletePost(postId: post.id);
    expect(cloudExists, isFalse);

    await repository.adoptAccount('uid-account-b');
    resumeSet.complete();
    for (var i = 0; i < 40 && cloudExists; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }

    expect(cloudExists, isFalse);
    pendingDeletes.adoptAccount('uid-account-a');
    expect(await pendingDeletes.ids(), contains(post.id));
  });

  test('account switch during publish does not recover the post into the next account', () async {
    final fs = _MockFirestore();
    final collection = _MockCollection();
    final doc = _MockDoc();
    final setStarted = Completer<void>();
    final resumeSet = Completer<void>();
    when(() => fs.collection('reflections_dev')).thenReturn(collection);
    when(() => collection.doc('switch-publish')).thenReturn(doc);
    when(() => doc.set(any())).thenAnswer((_) async {
      if (!setStarted.isCompleted) setStarted.complete();
      await resumeSet.future;
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    });

    final post = Post(
      id: 'switch-publish',
      authorName: 'Fellow Member',
      authorId: 'uid-account-a',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Stay with the first account.',
      timestamp: DateTime.utc(2026, 2, 1),
      reactions: const {},
    );
    final fallback = LocalPostRepository(isDevMode: false);
    final outbox = PendingPostOutbox(environment: 'dev', memory: {});
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: fallback,
      outbox: outbox,
      pendingDeletes: PendingDeleteStore(environment: 'dev', memory: {}),
    );
    await repository.adoptAccount('uid-account-a');

    final publishing = repository.createPost(post);
    await setStarted.future;
    await repository.adoptAccount('uid-account-b');
    resumeSet.complete();
    await publishing;

    expect(fallback.findPost(post.id), isNull);
    expect(await outbox.readAll(storageKey: outbox.storageKeyFor('uid-account-b')), isEmpty);
    expect(
      (await outbox.readAll(storageKey: outbox.storageKeyFor('uid-account-a')))
          .map((row) => row.id),
      contains(post.id),
    );
  });

  test('feed load does not wait for a slow pending delete retry', () async {
    final fs = _MockFirestore();
    final collection = _MockCollection();
    final doc = _MockDoc();
    final query = _MockQuery();
    final snapshot = _MockQuerySnapshot();
    final retryStarted = Completer<void>();
    final resumeRetry = Completer<void>();
    when(() => fs.collection('reflections_dev')).thenReturn(collection);
    when(() => collection.doc('slow-retry')).thenReturn(doc);
    when(() => collection.where('spaceKey', isEqualTo: 'prayer')).thenReturn(query);
    when(() => query.get()).thenAnswer((_) async => snapshot);
    when(() => snapshot.docs).thenReturn(const []);
    when(() => doc.delete()).thenAnswer((_) async {
      if (!retryStarted.isCompleted) retryStarted.complete();
      await resumeRetry.future;
    });

    final post = Post(
      id: 'slow-retry',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Do not block the feed.',
      timestamp: DateTime.utc(2026, 2, 2),
      reactions: const {},
    );
    final pendingDeletes = PendingDeleteStore(environment: 'dev', memory: {});
    expect(await pendingDeletes.add(post.id), isTrue);
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: LocalPostRepository(isDevMode: false),
      outbox: PendingPostOutbox(environment: 'dev', memory: {}),
      pendingDeletes: pendingDeletes,
    );

    final visible = await repository.getPosts(spaceKey: 'prayer');
    await retryStarted.future;
    expect(visible.where((row) => row.id == post.id), isEmpty);
    expect(resumeRetry.isCompleted, isFalse);
    resumeRetry.complete();
  });

  test('a failed server read does not retire a delete marker', () async {
    final fs = _MockFirestore();
    final collection = _MockCollection();
    final doc = _MockDoc();
    final query = _MockQuery();
    final snapshot = _MockQuerySnapshot();
    when(() => fs.collection('reflections_dev')).thenReturn(collection);
    when(() => collection.doc('server-missing')).thenReturn(doc);
    when(() => collection.where('spaceKey', isEqualTo: 'prayer')).thenReturn(query);
    when(() => query.get()).thenAnswer((_) async => snapshot);
    when(() => snapshot.docs).thenReturn(const []);
    when(() => doc.delete())
        .thenThrow(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'));
    when(() => doc.get(any()))
        .thenThrow(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'));

    final post = Post(
      id: 'server-missing',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Keep the marker until the server answers.',
      timestamp: DateTime.utc(2026, 2, 3),
      reactions: const {},
    );
    final pendingDeletes = PendingDeleteStore(environment: 'dev', memory: {});
    expect(await pendingDeletes.add(post.id), isTrue);
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: LocalPostRepository(isDevMode: false),
      outbox: PendingPostOutbox(environment: 'dev', memory: {}),
      pendingDeletes: pendingDeletes,
    );

    await repository.getPosts(spaceKey: 'prayer');
    expect(await pendingDeletes.ids(), contains(post.id));
  });
}

Future<void> _waitUntil(Future<bool> Function() done) async {
  for (var i = 0; i < 40; i++) {
    if (await done()) return;
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
}

class _GuestProfile extends MemberProfileNotifier {
  @override
  MemberProfile build() => const MemberProfile.guest();
}

class _FailingDeleteRepository extends LocalPostRepository {
  _FailingDeleteRepository({super.initialPosts});

  @override
  Future<void> deletePost({required String postId}) async {
    throw StateError('delete failed');
  }
}

class _OneShotGateOutbox extends PendingPostOutbox {
  _OneShotGateOutbox() : super(environment: 'dev', memory: {});

  final entered = Completer<void>();
  final _gate = Completer<void>();
  var _armed = false;

  void arm() => _armed = true;

  void release() {
    if (!_gate.isCompleted) _gate.complete();
  }

  @override
  Future<List<Post>?> readAllIfAvailable({String? storageKey}) async {
    final rows = await super.readAllIfAvailable(storageKey: storageKey);
    if (_armed) {
      _armed = false;
      if (!entered.isCompleted) entered.complete();
      await _gate.future;
    }
    return rows;
  }
}

class _GatedListMirror extends _MemoryMirror {
  final entered = Completer<void>();
  final _gate = Completer<void>();
  var _armed = false;

  void arm() => _armed = true;

  void release() {
    if (!_gate.isCompleted) _gate.complete();
  }

  @override
  Future<List<Post>> listPosts({required String spaceKey}) async {
    if (_armed) {
      _armed = false;
      if (!entered.isCompleted) entered.complete();
      await _gate.future;
    }
    return super.listPosts(spaceKey: spaceKey);
  }
}

class _FailingDeleteMirror extends _MemoryMirror {
  @override
  Future<void> deletePost({required String postId}) async {
    throw StateError('mirror delete failed');
  }
}

class _MemoryMirror implements ReflectionMirror {
  final posts = <String, Post>{};

  @override
  Future<void> upsertPost(Post post) async {
    posts[post.id] = post;
  }

  @override
  Future<void> deletePost({required String postId}) async {
    posts.remove(postId);
  }

  @override
  Future<void> incrementReaction({required String postId, required String column}) async {}

  @override
  Future<List<Post>> listPosts({required String spaceKey}) async =>
      posts.values.where((post) => post.spaceKey == spaceKey).toList();

  @override
  Stream<Post> watchPosts({required String spaceKey}) => const Stream.empty();

  @override
  Future<void> upsertDigest({
    required String spaceKey,
    required String summary,
    required int reflectionCount,
    required int affirmationCount,
  }) async {}
}

class _UnmountingFailRepository extends LocalPostRepository {
  _UnmountingFailRepository({super.initialPosts});

  final removed = Completer<void>();
  final fail = Completer<void>();

  @override
  Future<void> deletePost({required String postId}) async {
    await super.deletePost(postId: postId);
    if (!removed.isCompleted) removed.complete();
    await fail.future;
    throw StateError('delete failed');
  }
}

class _GatedUpsertMirror extends _MemoryMirror {
  final entered = Completer<void>();
  final settled = Completer<void>();
  final _gate = Completer<void>();

  void release() {
    if (!_gate.isCompleted) _gate.complete();
  }

  @override
  Future<void> upsertPost(Post post) async {
    if (!entered.isCompleted) entered.complete();
    await _gate.future;
    await super.upsertPost(post);
    if (!settled.isCompleted) settled.complete();
  }
}
