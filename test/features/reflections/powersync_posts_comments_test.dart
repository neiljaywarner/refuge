import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:powersync/powersync.dart';
import 'package:refuge4serverpod/src/core/config/feature_votes_backend_mode.dart';
import 'package:refuge4serverpod/src/core/config/posts_backend_mode.dart';
import 'package:refuge4serverpod/src/core/sync/powersync_upload_rejection.dart';
import 'package:refuge4serverpod/src/core/sync/saved_posts_sync_schema.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_comment_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/pending_post_outbox.dart';
import 'package:refuge4serverpod/src/features/reflections/data/posts_sync_providers.dart';
import 'package:refuge4serverpod/src/features/reflections/data/powersync_comment_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/powersync_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/powersync_queue_owner.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/comment.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/post.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Posts and comments backend flags', () {
    test('unknown define stays on Firestore', () {
      expect(resolvePostsBackendMode(define: '', isProduction: false), BackendMode.firestore);
      expect(
        resolveCommentsBackendMode(define: 'firestore', isProduction: false),
        BackendMode.firestore,
      );
    });

    test('empty define selects PowerSync when the sync stack is available', () {
      expect(
        resolvePostsBackendMode(define: '', isProduction: false, powerSyncAvailable: true),
        BackendMode.powersync,
      );
      expect(
        resolveCommentsBackendMode(define: '', isProduction: false, powerSyncAvailable: true),
        BackendMode.powersync,
      );
      expect(
        resolvePostsBackendMode(define: 'firestore', isProduction: false, powerSyncAvailable: true),
        BackendMode.firestore,
      );
    });

    test('powersync define selects PowerSync outside production', () {
      expect(
        resolvePostsBackendMode(define: 'powersync', isProduction: false),
        BackendMode.powersync,
      );
      expect(
        resolveCommentsBackendMode(define: ' PowerSync ', isProduction: false),
        BackendMode.powersync,
      );
    });

    test('production locks Firestore even when powersync is requested', () {
      expect(
        resolvePostsBackendMode(define: 'powersync', isProduction: true),
        BackendMode.firestore,
      );
      expect(
        resolveCommentsBackendMode(define: 'powersync', isProduction: true),
        BackendMode.firestore,
      );
    });

    test('unbound PowerSync does not select a database', () {
      resetPostsSyncSelection();
      addTearDown(resetPostsSyncSelection);
      expect(postsDatabaseOrFirestore(isProduction: false), isNull);
    });
  });

  group('PowerSync posts and comments store', () {
    late Directory tempDir;
    late PowerSyncDatabase database;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('posts-comments-sync-');
      database = PowerSyncDatabase(schema: refugeSyncSchemaFor(), path: '${tempDir.path}/posts.db');
      await database.initialize();
    });

    tearDown(() async {
      await database.close();
      await tempDir.delete(recursive: true);
    });

    test('schema includes synced belong_posts and belong_comments', () {
      final names = refugeSyncSchemaFor().tables.map((table) => table.name).toSet();
      expect(names, containsAll(['belong_posts', 'belong_comments']));
      final posts = refugeSyncSchemaFor().tables.firstWhere(
        (table) => table.name == 'belong_posts',
      );
      expect(posts.localOnly, isFalse);
    });

    test('created post is readable after the repository is reopened', () async {
      final fallback = LocalPostRepository(isDevMode: false, initialPosts: []);
      final repo = PowerSyncPostRepository(
        database: database,
        fallback: fallback,
        currentUid: () => 'member-a',
      );
      final created = await repo.createPost(
        Post(
          id: 'post-1',
          authorName: 'Community member',
          spaceKey: 'general_chat',
          toneTag: 'Support',
          content: 'A quiet evening reflection.',
          timestamp: DateTime.utc(2026, 12, 27, 18),
          reactions: const {},
          authorId: 'member-a',
        ),
      );
      expect(created.id, 'post-1');

      final reopened = PowerSyncPostRepository(
        database: database,
        fallback: LocalPostRepository(isDevMode: false, initialPosts: []),
        currentUid: () => 'member-a',
      );
      final posts = await reopened.getPosts(spaceKey: 'general_chat');
      expect(posts.map((post) => post.id), contains('post-1'));
      expect(
        posts.singleWhere((post) => post.id == 'post-1').content,
        'A quiet evening reflection.',
      );

      final queued = await database.getAll(
        "SELECT id FROM ps_crud WHERE json_extract(data, '\$.type') = 'belong_posts'",
      );
      expect(queued, isNotEmpty);
    });

    test('created comment is readable for its post after reopen', () async {
      final repo = PowerSyncCommentRepository(
        database: database,
        isDevMode: false,
        initialComments: [],
        currentUid: () => 'member-a',
      );
      await repo.addComment(
        Comment(
          id: 'comment-1',
          postId: 'post-1',
          authorName: 'Community member',
          content: 'Thank you for sharing.',
          timestamp: DateTime.utc(2026, 12, 27, 19),
        ),
      );

      final reopened = PowerSyncCommentRepository(
        database: database,
        isDevMode: false,
        initialComments: [],
        currentUid: () => 'member-a',
      );
      final comments = await reopened.getComments(postId: 'post-1');
      expect(comments.map((comment) => comment.id), contains('comment-1'));
      expect(reopened, isA<LocalCommentRepository>());
    });

    Future<void> seedPost(String id, String authorId, String name) => database.execute(
      'INSERT OR REPLACE INTO belong_posts (id, author_id, space_key, data, created_at) '
      'VALUES (?, ?, ?, ?, ?)',
      [
        id,
        authorId,
        'general_chat',
        jsonEncode(
          Post(
            id: id,
            authorName: name,
            spaceKey: 'general_chat',
            toneTag: 'Support',
            content: 'Seeded $id',
            timestamp: DateTime.utc(2026, 12, 27, 18),
            reactions: const {},
            authorId: authorId,
          ).toJson(),
        ),
        '2026-12-27T18:00:00.000Z',
      ],
    );

    Future<void> seedComment(String id, String authorId, String name) => database.execute(
      'INSERT OR REPLACE INTO belong_comments '
      '(id, author_id, post_id, parent_comment_id, data, created_at) VALUES (?, ?, ?, ?, ?, ?)',
      [
        id,
        authorId,
        'post-1',
        null,
        jsonEncode(
          Comment(
            id: id,
            postId: 'post-1',
            authorName: name,
            content: 'Seeded $id',
            timestamp: DateTime.utc(2026, 12, 27, 19),
          ).toJson(),
        ),
        '2026-12-27T19:00:00.000Z',
      ],
    );

    Future<Set<String>> ids(String table) async => {
      for (final row in await database.getAll('SELECT id FROM $table')) row['id']! as String,
    };

    test('deleteByAuthor never matches shared rows by display name', () async {
      await seedPost('post-a', 'member-a', 'Community member');
      await seedPost('post-b', 'member-b', 'Community member');
      await seedComment('comment-a', 'member-a', 'Community member');
      await seedComment('comment-b', 'member-b', 'Community member');
      final posts = PowerSyncPostRepository(
        database: database,
        fallback: LocalPostRepository(isDevMode: false, initialPosts: []),
        currentUid: () => 'moderator',
      );
      final comments = PowerSyncCommentRepository(
        database: database,
        isDevMode: false,
        initialComments: [],
        currentUid: () => 'moderator',
      );

      await expectLater(
        posts.deleteByAuthor(authorName: 'Community member', authorId: 'member-a'),
        throwsA(isA<PowerSyncEraseUnconfirmedException>()),
      );
      await expectLater(
        posts.deleteByAuthor(authorName: 'community member'),
        throwsA(isA<PowerSyncEraseUnconfirmedException>()),
      );
      await expectLater(
        comments.deleteByAuthor(authorName: 'Community member', authorId: 'member-a'),
        throwsA(isA<PowerSyncEraseUnconfirmedException>()),
      );
      await expectLater(
        comments.deleteByAuthor(authorName: 'community member'),
        throwsA(isA<PowerSyncEraseUnconfirmedException>()),
      );

      expect(await ids('belong_posts'), containsAll(['post-a', 'post-b']));
      expect(await ids('belong_comments'), containsAll(['comment-a', 'comment-b']));
    });

    test('a member erasing their own rows deletes by author_id only', () async {
      await seedPost('post-a', 'member-a', 'Community member');
      await seedPost('post-b', 'member-b', 'Community member');
      final posts = PowerSyncPostRepository(
        database: database,
        fallback: LocalPostRepository(isDevMode: false, initialPosts: []),
        currentUid: () => 'member-a',
      );
      await expectLater(
        posts.deleteByAuthor(authorName: 'Community member', authorId: 'member-a'),
        throwsA(isA<PowerSyncEraseUnconfirmedException>()),
      );
      expect(await ids('belong_posts'), {'post-b'});
    });

    test('signed-out reads hide cached posts and comments but keep queued writes', () async {
      await seedPost('post-a', 'member-a', 'Community member');
      await seedComment('comment-a', 'member-a', 'Community member');
      String? uid = 'member-a';
      final posts = PowerSyncPostRepository(
        database: database,
        fallback: LocalPostRepository(isDevMode: false, initialPosts: []),
        currentUid: () => uid,
      );
      final comments = PowerSyncCommentRepository(
        database: database,
        isDevMode: false,
        initialComments: [],
        currentUid: () => uid,
      );
      expect(await posts.getPosts(spaceKey: 'general_chat'), isNotEmpty);
      expect(await comments.getComments(postId: 'post-1'), isNotEmpty);

      final seenPosts = <List<Post>>[];
      final seenComments = <List<Comment>>[];
      final postSub = posts.watchPosts(spaceKey: 'general_chat').listen(seenPosts.add);
      final commentSub = comments.watchComments(postId: 'post-1').listen(seenComments.add);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(seenPosts.last.map((post) => post.id), contains('post-a'));

      uid = null;
      await posts.adoptAccount(null);
      comments.adoptAccount(null);
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(await posts.getPosts(spaceKey: 'general_chat'), isEmpty);
      expect(await comments.getComments(postId: 'post-1'), isEmpty);
      expect(seenPosts.last, isEmpty);
      expect(seenComments.last, isEmpty);
      expect(await ids('belong_posts'), contains('post-a'));
      await postSub.cancel();
      await commentSub.cancel();
    });

    test('a post the fallback reports as failed is not queued', () async {
      final posts = PowerSyncPostRepository(
        database: database,
        fallback: _FailedPostRepository(),
        currentUid: () => 'member-a',
      );
      final result = await posts.createPost(
        Post(
          id: 'post-failed',
          authorName: 'Community member',
          spaceKey: 'general_chat',
          toneTag: 'Support',
          content: 'Not saved',
          timestamp: DateTime.utc(2026, 12, 27, 18),
          reactions: const {},
          authorId: 'member-a',
        ),
      );
      expect(result.publishStatus, PostPublishStatus.failed);
      expect(await ids('belong_posts'), isEmpty);
    });

    test('a post or comment is not confirmed when the SQLite write fails', () async {
      final closedDir = await Directory.systemTemp.createTemp('posts-comments-closed-');
      final closed = PowerSyncDatabase(
        schema: refugeSyncSchemaFor(),
        path: '${closedDir.path}/closed.db',
      );
      await closed.initialize();
      await closed.close();
      addTearDown(() => closedDir.delete(recursive: true));

      final posts = PowerSyncPostRepository(
        database: closed,
        fallback: LocalPostRepository(isDevMode: false, initialPosts: []),
        currentUid: () => 'member-a',
      );
      final saved = await posts.createPost(
        Post(
          id: 'post-kept',
          authorName: 'Community member',
          spaceKey: 'general_chat',
          toneTag: 'Support',
          content: 'Accepted by the fallback',
          timestamp: DateTime.utc(2026, 12, 27, 18),
          reactions: const {},
          authorId: 'member-a',
        ),
      );
      expect(saved.id, 'post-kept');
      expect(saved.publishStatus, PostPublishStatus.failed);

      final comments = PowerSyncCommentRepository(
        database: closed,
        isDevMode: false,
        initialComments: [],
        currentUid: () => 'member-a',
      );
      await expectLater(
        comments.addComment(
          Comment(
            id: 'comment-kept',
            postId: 'post-1',
            authorName: 'Community member',
            content: 'Accepted by the fallback',
            timestamp: DateTime.utc(2026, 12, 27, 19),
          ),
        ),
        throwsStateError,
      );
      expect(await comments.getComments(postId: 'post-1'), isEmpty);
    });

    test('outbox replay keeps the draft after sign-out during the lookup', () async {
      SharedPreferences.setMockInitialValues({});
      final pending = Post(
        id: 'post-outbox-race',
        authorName: 'Community member',
        spaceKey: 'general_chat',
        toneTag: 'Support',
        content: 'Queued before the lookup finished.',
        timestamp: DateTime.utc(2026, 12, 27, 18),
        reactions: const {},
        authorId: 'member-a',
        publishStatus: PostPublishStatus.pending,
      );
      final outbox = PendingPostOutbox(environment: 'prod', accountId: 'member-a');
      expect(await outbox.enqueue(pending), isTrue);

      final lookupStarted = Completer<void>();
      final releaseLookup = Completer<void>();
      final fallback = LocalPostRepository(isDevMode: false, initialPosts: []);
      final repo = PowerSyncPostRepository(
        database: database,
        fallback: fallback,
        currentUid: () => 'member-a',
        existingPostLookup: (id) async {
          if (!lookupStarted.isCompleted) lookupStarted.complete();
          await releaseLookup.future;
          final row = await database.getOptional('SELECT id FROM belong_posts WHERE id = ?', [id]);
          return row != null;
        },
      );
      addTearDown(repo.disposeRejections);

      final replay = repo.adoptAccount('member-a');
      await lookupStarted.future;
      final signedOut = repo.adoptAccount(null);
      releaseLookup.complete();
      await replay;
      await signedOut;

      expect(fallback.cachedPost('post-outbox-race'), isNull);
      expect(
        (await repo.getPosts(spaceKey: 'general_chat')).map((post) => post.id),
        isNot(contains('post-outbox-race')),
      );
      expect(await outbox.ids(), contains('post-outbox-race'));
    });

    test('a persisted outbox reflection is uploaded when PowerSync becomes available', () async {
      SharedPreferences.setMockInitialValues({});
      final pending = Post(
        id: 'post-outbox',
        authorName: 'Community member',
        spaceKey: 'general_chat',
        toneTag: 'Support',
        content: 'Queued before PowerSync opened.',
        timestamp: DateTime.utc(2026, 12, 27, 18),
        reactions: const {},
        authorId: 'member-a',
        publishStatus: PostPublishStatus.pending,
      );
      final outbox = PendingPostOutbox(environment: 'prod', accountId: 'member-a');
      expect(await outbox.enqueue(pending), isTrue);

      final repo = PowerSyncPostRepository(
        database: database,
        fallback: LocalPostRepository(isDevMode: false, initialPosts: []),
        currentUid: () => 'member-a',
      );
      await repo.adoptAccount('member-a');
      final posts = await repo.getPosts(spaceKey: 'general_chat');
      expect(posts.map((post) => post.id), contains('post-outbox'));
      expect(
        posts.singleWhere((post) => post.id == 'post-outbox').content,
        'Queued before PowerSync opened.',
      );
      expect(await ids('belong_posts'), contains('post-outbox'));
      expect(await outbox.ids(), isNot(contains('post-outbox')));
    });

    for (final nextAccount in <String?>[null, 'member-b']) {
      test(
        'outbox replay keeps the draft when session changes to ${nextAccount ?? 'signed out'} during lookup',
        () async {
          SharedPreferences.setMockInitialValues({});
          final pending = Post(
            id: 'post-outbox',
            authorName: 'Community member',
            spaceKey: 'general_chat',
            toneTag: 'Support',
            content: 'Queued before PowerSync opened.',
            timestamp: DateTime.utc(2026, 12, 27, 18),
            reactions: const {},
            authorId: 'member-a',
            publishStatus: PostPublishStatus.pending,
          );
          final outbox = PendingPostOutbox(environment: 'prod', accountId: 'member-a');
          final fallback = LocalPostRepository(isDevMode: false, initialPosts: []);
          expect(await outbox.enqueue(pending), isTrue);
          late PowerSyncPostRepository repo;
          var checks = 0;
          Future<void>? switching;
          repo = PowerSyncPostRepository(
            database: database,
            fallback: fallback,
            currentUid: () {
              checks++;
              // The sixth identity check immediately precedes the database lookup.
              if (checks == 6) {
                scheduleMicrotask(() {
                  switching = repo.adoptAccount(nextAccount);
                });
              }
              return 'member-a';
            },
          );
          addTearDown(repo.disposeRejections);
          await repo.getPosts(spaceKey: 'general_chat');
          expect(switching, isNotNull);
          await switching;

          expect(await outbox.ids(), contains('post-outbox'));
          expect(await ids('belong_posts'), isNot(contains('post-outbox')));
          expect(
            (await fallback.getPosts(spaceKey: 'general_chat')).map((post) => post.id),
            isNot(contains('post-outbox')),
          );
          expect(
            (await repo.getPosts(spaceKey: 'general_chat')).map((post) => post.id),
            isNot(contains('post-outbox')),
          );

          await repo.adoptAccount('member-a');
          expect(await outbox.ids(), isNot(contains('post-outbox')));
          expect(await ids('belong_posts'), contains('post-outbox'));
        },
      );
    }

    test('a rejected post stays out of later feed reads', () async {
      final fallback = LocalPostRepository(isDevMode: false, initialPosts: []);
      final repo = PowerSyncPostRepository(
        database: database,
        fallback: fallback,
        currentUid: () => 'member-a',
      );
      await repo.adoptAccount('member-a');
      final created = await repo.createPost(
        Post(
          id: 'post-refused',
          authorName: 'Community member',
          spaceKey: 'general_chat',
          toneTag: 'Support',
          content: 'Please keep these words.',
          timestamp: DateTime.utc(2026, 12, 27, 18),
          reactions: const {},
          authorId: 'member-a',
        ),
      );
      expect(created.publishStatus, PostPublishStatus.confirmed);
      expect(
        (await repo.getPosts(spaceKey: 'general_chat')).map((post) => post.id),
        contains('post-refused'),
      );

      powerSyncUploadRejectionBus.publish(
        const PowerSyncRejectedWrite(
          table: 'belong_posts',
          id: 'post-refused',
          content: 'Please keep these words.',
          authorId: 'member-a',
          spaceKey: 'general_chat',
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(
        (await repo.getPosts(spaceKey: 'general_chat')).map((post) => post.id),
        isNot(contains('post-refused')),
      );
      expect(
        (await repo.watchPosts(spaceKey: 'general_chat').first).map((post) => post.id),
        isNot(contains('post-refused')),
      );
      expect(await ids('belong_posts'), contains('post-refused'));
      powerSyncUploadRejectionBus.consume(
        const PowerSyncRejectedWrite(
          table: 'belong_posts',
          id: 'post-refused',
          content: 'Please keep these words.',
        ),
      );
    });

    test('imported bookmark snapshot is dropped on sign-out and account switch', () async {
      final psOnly = Post(
        id: 'ps-bookmark-only',
        authorName: 'Member A',
        spaceKey: 'general_chat',
        toneTag: 'Support',
        content: 'Private PowerSync reflection',
        timestamp: DateTime.utc(2026, 12, 27, 20),
        reactions: const {},
        authorId: 'member-a',
      );
      await database.execute(
        'INSERT INTO belong_posts (id, author_id, space_key, data, created_at) VALUES (?, ?, ?, ?, ?)',
        [psOnly.id, 'member-a', 'general_chat', jsonEncode(psOnly.toJson()), ''],
      );
      final posts = PowerSyncPostRepository(
        database: database,
        fallback: LocalPostRepository(isDevMode: false, initialPosts: []),
        currentUid: () => 'member-a',
      );
      await posts.adoptAccount('member-a');
      await posts.toggleSavePost(postId: psOnly.id);
      expect((await posts.getSavedPosts()).map((p) => p.id), contains(psOnly.id));

      // Sign out: imported snapshot must not stay readable in fallback feed.
      await posts.adoptAccount(null);
      expect(
        (await posts.getPosts(spaceKey: 'general_chat')).map((p) => p.id),
        isNot(contains(psOnly.id)),
      );
      final watched = await posts.watchPosts(spaceKey: 'general_chat').first;
      expect(watched.map((p) => p.id), isNot(contains(psOnly.id)));
    });

    test(
      'synced rows with incompatible JSON field types are skipped without breaking reads',
      () async {
        final validPost = Post(
          id: 'post-valid',
          authorName: 'Community member',
          spaceKey: 'general_chat',
          toneTag: 'Support',
          content: 'Valid reflection',
          timestamp: DateTime.utc(2026, 12, 27, 21),
          reactions: const {},
          authorId: 'member-a',
        );
        await database.execute(
          'INSERT INTO belong_posts (id, author_id, space_key, data, created_at) VALUES (?, ?, ?, ?, ?)',
          ['post-bad', 'member-a', 'general_chat', '{"id":"post-bad","content":17}', ''],
        );
        await database.execute(
          'INSERT INTO belong_posts (id, author_id, space_key, data, created_at) VALUES (?, ?, ?, ?, ?)',
          [validPost.id, 'member-a', 'general_chat', jsonEncode(validPost.toJson()), ''],
        );
        final posts = PowerSyncPostRepository(
          database: database,
          fallback: LocalPostRepository(isDevMode: false, initialPosts: []),
          currentUid: () => 'member-a',
        );
        expect((await posts.getPosts(spaceKey: 'general_chat')).map((p) => p.id), ['post-valid']);
        expect(
          (await posts.watchPosts(spaceKey: 'general_chat').firstWhere((l) => l.isNotEmpty))
              .map((p) => p.id),
          ['post-valid'],
        );

        final validComment = Comment(
          id: 'comment-valid',
          postId: 'post-valid',
          authorName: 'Community member',
          content: 'Valid comment',
          timestamp: DateTime.utc(2026, 12, 27, 21, 5),
        );
        await database.execute(
          'INSERT INTO belong_comments (id, author_id, post_id, parent_comment_id, data, created_at) VALUES (?, ?, ?, ?, ?, ?)',
          ['comment-bad', 'member-a', 'post-valid', null, '{"id":"comment-bad","content":17}', ''],
        );
        await database.execute(
          'INSERT INTO belong_comments (id, author_id, post_id, parent_comment_id, data, created_at) VALUES (?, ?, ?, ?, ?, ?)',
          [validComment.id, 'member-a', 'post-valid', null, jsonEncode(validComment.toJson()), ''],
        );
        final comments = PowerSyncCommentRepository(
          database: database,
          isDevMode: false,
          initialComments: [],
          currentUid: () => 'member-a',
        );
        expect((await comments.getComments(postId: 'post-valid')).map((c) => c.id), [
          'comment-valid',
        ]);
        expect(
          (await comments.watchComments(postId: 'post-valid').firstWhere((l) => l.isNotEmpty))
              .map((c) => c.id),
          ['comment-valid'],
        );
      },
    );

    test(
      'stale toggleSavePost does not import snapshot or mutate bookmarks after sign-out',
      () async {
        final psOnly = Post(
          id: 'ps-race-bookmark',
          authorName: 'Member A',
          spaceKey: 'general_chat',
          toneTag: 'Support',
          content: 'Race-condition PowerSync reflection',
          timestamp: DateTime.utc(2026, 12, 27, 22),
          reactions: const {},
          authorId: 'member-a',
        );
        await database.execute(
          'INSERT INTO belong_posts (id, author_id, space_key, data, created_at) VALUES (?, ?, ?, ?, ?)',
          [psOnly.id, 'member-a', 'general_chat', jsonEncode(psOnly.toJson()), ''],
        );
        final fallback = LocalPostRepository(isDevMode: false, initialPosts: []);
        final posts = PowerSyncPostRepository(
          database: database,
          fallback: fallback,
          currentUid: () => 'member-a',
        );
        await posts.adoptAccount('member-a');

        final toggleFuture = posts.toggleSavePost(postId: psOnly.id);
        await posts.adoptAccount(null);
        await toggleFuture;

        expect(
          (await posts.getPosts(spaceKey: 'general_chat')).map((p) => p.id),
          isNot(contains(psOnly.id)),
        );
        expect(fallback.isPostSaved(psOnly.id), isFalse);
      },
    );
  });
}

class _FailedPostRepository extends LocalPostRepository {
  _FailedPostRepository() : super(isDevMode: false, initialPosts: []);

  @override
  Future<Post> createPost(Post post) async =>
      post.copyWith(publishStatus: PostPublishStatus.failed);
}
