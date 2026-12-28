import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:powersync/powersync.dart';
import 'package:refuge4serverpod/src/core/config/feature_votes_backend_mode.dart';
import 'package:refuge4serverpod/src/core/config/posts_backend_mode.dart';
import 'package:refuge4serverpod/src/core/sync/saved_posts_sync_schema.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_comment_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/posts_sync_providers.dart';
import 'package:refuge4serverpod/src/features/reflections/data/powersync_comment_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/powersync_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/comment.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/post.dart';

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
  });
}
