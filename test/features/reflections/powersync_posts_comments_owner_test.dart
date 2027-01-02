import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:powersync/powersync.dart';
import 'package:refuge4serverpod/src/core/sync/feature_votes_sync_schema.dart';
import 'package:refuge4serverpod/src/core/sync/gateway_powersync_connector.dart';
import 'package:refuge4serverpod/src/core/sync/saved_posts_sync_schema.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/powersync_comment_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/powersync_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/powersync_queue_owner.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/comment.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/post.dart';

final _schema = Schema([...refugeSyncSchemaFor().tables, syncOwnerTable]);

Post _post(String id, String authorId) => Post(
  id: id,
  authorName: 'Community member',
  spaceKey: 'general_chat',
  toneTag: 'Support',
  content: 'Reflection $id',
  timestamp: DateTime.utc(2026, 12, 27, 18),
  reactions: const {},
  authorId: authorId,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late PowerSyncDatabase database;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('posts-comments-owner-');
    database = PowerSyncDatabase(schema: _schema, path: '${tempDir.path}/posts.db');
    await database.initialize();
  });

  tearDown(() async {
    await database.close();
    await tempDir.delete(recursive: true);
  });

  Future<Set<String>> ids(String table) async => {
    for (final row in await database.getAll('SELECT id FROM $table')) row['id']! as String,
  };

  Future<void> claim(String uid) async {
    await database.execute('DELETE FROM sync_owner');
    await database.execute('INSERT INTO sync_owner (id, uid) VALUES (?, ?)', ['owner', uid]);
  }

  test('a post finished after another account claimed the queue is not enqueued', () async {
    await claim('member-a');
    final posts = PowerSyncPostRepository(
      database: database,
      fallback: LocalPostRepository(isDevMode: false, initialPosts: []),
      currentUid: () => 'member-a',
    );
    await posts.createPost(_post('post-a', 'member-a'));
    expect(await ids('belong_posts'), contains('post-a'));

    // Account B claims the shared queue before A's earlier write reaches SQLite.
    final late = PowerSyncPostRepository(
      database: database,
      fallback: _SwitchingPostRepository(() => claim('member-b')),
      currentUid: () => 'member-a',
    );
    final refused = await late.createPost(_post('post-late', 'member-a'));
    expect(refused.publishStatus, PostPublishStatus.failed);
    expect(await ids('belong_posts'), isNot(contains('post-late')));
  });

  test('a comment finished after another account claimed the queue is not enqueued', () async {
    await claim('member-a');
    await claim('member-b');
    final comments = PowerSyncCommentRepository(
      database: database,
      isDevMode: false,
      initialComments: [],
      currentUid: () => 'member-a',
    );
    await expectLater(
      comments.addComment(
        Comment(
          id: 'comment-late',
          postId: 'post-1',
          authorName: 'Community member',
          content: 'Late comment',
          timestamp: DateTime.utc(2026, 12, 27, 19),
        ),
      ),
      throwsStateError,
    );
    expect(await ids('belong_comments'), isNot(contains('comment-late')));
    expect(await comments.getComments(postId: 'post-1'), isEmpty);
  });

  test('a 403 on one queued delete does not block later uploads', () async {
    await database.execute(
      'INSERT INTO belong_posts (id, author_id, space_key, data, created_at) VALUES (?, ?, ?, ?, ?)',
      [
        'post-other',
        'member-b',
        'general_chat',
        jsonEncode(_post('post-other', 'member-b').toJson()),
        '',
      ],
    );
    await database.execute('DELETE FROM belong_posts WHERE id = ?', ['post-other']);
    await database.execute(
      'INSERT INTO feature_votes (id, votes, voter_ids, updated_at) VALUES (?, ?, ?, ?)',
      ['vote-1', 1, '[]', ''],
    );

    final bodies = <String>[];
    final connector = GatewayPowerSyncConnector(
      gatewayBaseUrl: 'https://gateway.example.test',
      powerSyncUrl: 'https://gateway.example.test',
      getIdToken: () async => 'id-token',
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/api/auth/token')) {
          return http.Response(jsonEncode({'token': 'sync-jwt'}), 200);
        }
        bodies.add(request.body);
        if (request.body.contains('post-other')) {
          return http.Response('{"error":"row is owned by someone else"}', 403);
        }
        return http.Response('{"applied":1}', 200);
      }),
    );

    // Each refusal is terminal for its own transaction and stops that drain.
    for (var drain = 0; drain < 3; drain++) {
      try {
        await connector.uploadData(database);
      } on GatewayUploadRejectedException catch (error) {
        expect(error.failure.statusCode, 403);
      }
    }
    expect(bodies.any((body) => body.contains('"op":"DELETE"')), isTrue);
    expect(bodies.any((body) => body.contains('vote-1')), isTrue);
    expect(await database.getNextCrudTransaction(), isNull);
  });

  Future<void> seedPost(String id, String authorId) => database.execute(
    'INSERT INTO belong_posts (id, author_id, space_key, data, created_at) VALUES (?, ?, ?, ?, ?)',
    [id, authorId, 'general_chat', jsonEncode(_post(id, authorId).toJson()), ''],
  );

  Future<void> seedComment(String id, String authorId) => database.execute(
    'INSERT INTO belong_comments '
    '(id, author_id, post_id, parent_comment_id, data, created_at) VALUES (?, ?, ?, ?, ?, ?)',
    [
      id,
      authorId,
      'post-1',
      null,
      jsonEncode({'id': id, 'postId': 'post-1'}),
      '',
    ],
  );

  test('a self-erase checks sync_owner, not the repository viewer, inside the delete', () async {
    await seedPost('post-a', 'member-a');
    await seedPost('post-b', 'member-b');
    await seedComment('comment-a', 'member-a');
    await seedComment('comment-b', 'member-b');
    final posts = PowerSyncPostRepository(
      database: database,
      fallback: LocalPostRepository(isDevMode: false, initialPosts: []),
      currentUid: () => 'member-a',
    );
    final comments = PowerSyncCommentRepository(
      database: database,
      isDevMode: false,
      initialComments: [],
      currentUid: () => 'member-a',
    );

    // Another tab claims the shared queue while this repository still views member-a.
    await claim('member-b');
    await expectLater(
      posts.deleteByAuthor(authorName: 'Community member', authorId: 'member-a'),
      throwsA(isA<PowerSyncEraseUnconfirmedException>()),
    );
    await expectLater(
      comments.deleteByAuthor(authorName: 'Community member', authorId: 'member-a'),
      throwsA(isA<PowerSyncEraseUnconfirmedException>()),
    );
    expect(await ids('belong_posts'), containsAll(['post-a', 'post-b']));
    expect(await ids('belong_comments'), containsAll(['comment-a', 'comment-b']));

    // Once the queue belongs to member-a again, the self-erase deletes only their
    // local rows and still fails closed so offline or HTTP 403 uploads cannot mark
    // server-side PowerSync erase complete.
    await claim('member-a');
    await expectLater(
      posts.deleteByAuthor(authorName: 'Community member', authorId: 'member-a'),
      throwsA(isA<PowerSyncEraseUnconfirmedException>()),
    );
    await expectLater(
      comments.deleteByAuthor(authorName: 'Community member', authorId: 'member-a'),
      throwsA(isA<PowerSyncEraseUnconfirmedException>()),
    );
    expect(await ids('belong_posts'), {'post-b'});
    expect(await ids('belong_comments'), {'comment-b'});
  });

  test('an unclaimed write stamps sync_owner so member B first claim clears it', () async {
    final posts = PowerSyncPostRepository(
      database: database,
      fallback: LocalPostRepository(isDevMode: false, initialPosts: []),
      currentUid: () => 'member-a',
    );
    await posts.createPost(_post('post-unclaimed', 'member-a'));
    final ownerRow = await database.getOptional('SELECT uid FROM sync_owner');
    expect(ownerRow?['uid'], 'member-a');
    expect(await database.getNextCrudTransaction(), isNotNull);

    // Member B runs the same _claimQueue transaction as FeatureVotesPowerSyncHandle.
    await database.writeTransaction((tx) async {
      final owner = (await tx.getOptional('SELECT uid FROM sync_owner'))?['uid'];
      if (owner != null && owner != 'member-b') {
        await tx.execute('SELECT powersync_clear(0)');
      }
      await tx.execute('DELETE FROM sync_owner');
      await tx.execute('INSERT INTO sync_owner (id, uid) VALUES (?, ?)', ['owner', 'member-b']);
    });

    expect(await database.getNextCrudTransaction(), isNull);
    expect(await ids('belong_posts'), isEmpty);
  });
}

class _SwitchingPostRepository extends LocalPostRepository {
  _SwitchingPostRepository(this.onCreate) : super(isDevMode: false, initialPosts: []);

  final Future<void> Function() onCreate;

  @override
  Future<Post> createPost(Post post) async {
    final saved = await super.createPost(post);
    await onCreate();
    return saved;
  }
}
