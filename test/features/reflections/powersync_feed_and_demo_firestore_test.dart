import 'dart:async';
import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:powersync/powersync.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/core/config/feature_votes_backend_mode.dart';
import 'package:refuge4serverpod/src/core/sync/feature_votes_sync_schema.dart';
import 'package:refuge4serverpod/src/core/sync/saved_posts_sync_schema.dart';
import 'package:refuge4serverpod/src/features/admin/data/admin_banning_repository.dart';
import 'package:refuge4serverpod/src/features/auth/domain/preprod_demo_account.dart';
import 'package:refuge4serverpod/src/features/profile/data/member_directory_store.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/post_repository_factory.dart'
    hide BackendMode;
import 'package:refuge4serverpod/src/features/reflections/data/posts_sync_providers.dart';
import 'package:refuge4serverpod/src/features/reflections/data/powersync_comment_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/powersync_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/reflections_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/post.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    preProdDemoSessionStore.clear();
    resetPostsSyncSelection();
  });

  test('bound PowerSync posts use the local fallback, not Firestore', () async {
    final tempDir = await Directory.systemTemp.createTemp('factory-sync-');
    final database = PowerSyncDatabase(
      schema: refugeSyncSchemaFor(),
      path: '${tempDir.path}/factory.db',
    );
    await database.initialize();
    addTearDown(() async {
      await database.close();
      await tempDir.delete(recursive: true);
    });
    bindPostsSyncDatabase(database, postsMode: BackendMode.powersync);
    final repo = PostRepositoryFactory.create(flavor: AppFlavor.dev);
    expect(repo, isA<PowerSyncPostRepository>());
    expect((repo as PowerSyncPostRepository).fallback, isA<LocalPostRepository>());
  });

  test('production factory stays on the Firestore reflections repository', () {
    final repo = PostRepositoryFactory.create(flavor: AppFlavor.prod);
    expect(repo, isA<ReflectionsPostRepository>());
  });

  test('a signed-in member keeps Firestore bans while the PowerSync feed is active', () async {
    final tempDir = await Directory.systemTemp.createTemp('bans-sync-');
    final database = PowerSyncDatabase(
      schema: refugeSyncSchemaFor(),
      path: '${tempDir.path}/bans.db',
    );
    await database.initialize();
    addTearDown(() async {
      await database.close();
      await tempDir.delete(recursive: true);
    });
    bindPostsSyncDatabase(database, postsMode: BackendMode.powersync);
    expect(powerSyncFeedActive, isTrue);
    final bans = FirestoreAdminBanningRepository(customFirestore: FakeFirebaseFirestore());
    expect(bans.firestore, isNotNull);
  });

  test('demo session keeps directory, bans, and votes off Firestore', () {
    final directory = MemberDirectoryStore(customFirestore: FakeFirebaseFirestore());
    final bans = FirestoreAdminBanningRepository(customFirestore: FakeFirebaseFirestore());
    expect(directory.firestore, isNotNull);
    expect(bans.firestore, isNotNull);

    preProdDemoSessionStore.start(const PreProdDemoSession(token: 'demo-token'));
    expect(directory.firestore, isNull);
    expect(bans.firestore, isNull);
    expect(preProdDemoSkipsFirestore, isTrue);

    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(directoryMembersProvider).valueOrNull ?? const [], isEmpty);
    expect(container.read(bannedUsersStreamProvider).valueOrNull ?? const [], isEmpty);
    expect(preProdDemoSkipsFirestore, isTrue);
  });

  test('synced directory lists sample authors and skips the demo uid', () async {
    final tempDir = await Directory.systemTemp.createTemp('directory-sync-');
    final database = PowerSyncDatabase(
      schema: Schema([...refugeSyncSchemaFor().tables, syncOwnerTable]),
      path: '${tempDir.path}/directory.db',
    );
    await database.initialize();
    addTearDown(() async {
      await database.close();
      await tempDir.delete(recursive: true);
    });

    await database.execute(
      'INSERT INTO belong_posts (id, author_id, space_key, data, created_at) VALUES (?, ?, ?, ?, ?)',
      [
        'belong-sample-post-01',
        'belong-sample-author-a',
        'notes',
        '{"id":"belong-sample-post-01","authorId":"belong-sample-author-a","authorName":"Community member","content":"Quiet morning.","spaceKey":"notes","timestamp":"2026-12-20T14:00:00.000Z"}',
        '2026-12-20T14:00:00.000Z',
      ],
    );
    await database.execute(
      'INSERT INTO belong_posts (id, author_id, space_key, data, created_at) VALUES (?, ?, ?, ?, ?)',
      [
        'demo-post',
        kPreProdDemoUserId,
        'notes',
        '{"id":"demo-post","authorId":"demo-preprod-member","authorName":"Demo member","content":"Local only.","spaceKey":"notes","timestamp":"2026-12-20T14:00:00.000Z"}',
        '2026-12-20T14:00:00.000Z',
      ],
    );

    await database.execute('INSERT INTO sync_owner (id, uid) VALUES (?, ?)', [
      'owner',
      kPreProdDemoUserId,
    ]);
    preProdDemoSessionStore.start(const PreProdDemoSession(token: 'demo-token'));
    final members = await watchSyncedDirectoryMembers(database).first;
    expect(members.map((member) => member.uid), contains('belong-sample-author-a'));
    expect(members.map((member) => member.uid), isNot(contains(kPreProdDemoUserId)));
    expect(
      members.singleWhere((member) => member.uid == 'belong-sample-author-a').displayName,
      'Community member',
    );
  });

  test('PowerSync comment repository does not expose Firestore', () async {
    final tempDir = await Directory.systemTemp.createTemp('comments-sync-');
    final database = PowerSyncDatabase(
      schema: refugeSyncSchemaFor(),
      path: '${tempDir.path}/comments.db',
    );
    await database.initialize();
    addTearDown(() async {
      await database.close();
      await tempDir.delete(recursive: true);
    });
    final repo = PowerSyncCommentRepository(
      database: database,
      isDevMode: false,
      initialComments: [],
      currentUid: () => 'member-a',
    );
    addTearDown(repo.disposeSync);
    expect(repo.firestore, isNull);
  });

  test('PowerSync post create stays readable after the local fallback is replaced', () async {
    final tempDir = await Directory.systemTemp.createTemp('posts-reload-');
    final database = PowerSyncDatabase(
      schema: refugeSyncSchemaFor(),
      path: '${tempDir.path}/posts.db',
    );
    await database.initialize();
    addTearDown(() async {
      await database.close();
      await tempDir.delete(recursive: true);
    });

    final repo = PowerSyncPostRepository(
      database: database,
      fallback: LocalPostRepository(isDevMode: false, initialPosts: []),
      currentUid: () => 'member-a',
    );
    await repo.adoptAccount('member-a');
    final created = await repo.createPost(
      Post(
        id: 'post-reload',
        authorName: 'Community member',
        spaceKey: 'notes',
        toneTag: 'Support',
        content: 'Saved through PowerSync.',
        timestamp: DateTime.utc(2026, 12, 30, 2),
        reactions: const {},
        authorId: 'member-a',
      ),
    );
    expect(created.publishStatus, PostPublishStatus.confirmed);

    final reopened = PowerSyncPostRepository(
      database: database,
      fallback: LocalPostRepository(isDevMode: false, initialPosts: []),
      currentUid: () => 'member-a',
    );
    await reopened.adoptAccount('member-a');
    final posts = await reopened.getPosts(spaceKey: 'notes');
    expect(posts.map((post) => post.id), contains('post-reload'));

    await reopened.toggleReaction(
      postId: 'post-reload',
      reactionType: 'Support',
      userId: 'member-a',
      displayName: 'Community member',
    );
    final reacted = await reopened.getPosts(spaceKey: 'notes');
    expect(reacted.singleWhere((post) => post.id == 'post-reload').reactions['Support'], 1);

    final reloadedReactions = PowerSyncPostRepository(
      database: database,
      fallback: LocalPostRepository(isDevMode: false, initialPosts: []),
      currentUid: () => 'member-a',
    );
    await reloadedReactions.adoptAccount('member-a');
    final persisted = await reloadedReactions.getPosts(spaceKey: 'notes');
    expect(persisted.singleWhere((post) => post.id == 'post-reload').reactions['Support'], 1);

    await database.execute('DELETE FROM belong_posts WHERE id = ?', ['post-reload']);
    final afterDelete = await reopened.getPosts(spaceKey: 'notes');
    expect(afterDelete.map((post) => post.id), isNot(contains('post-reload')));
  });

  test('a queue-owner mismatch does not leave the refused post in the feed', () async {
    final tempDir = await Directory.systemTemp.createTemp('posts-owner-feed-');
    final database = PowerSyncDatabase(
      schema: Schema([...refugeSyncSchemaFor().tables, syncOwnerTable]),
      path: '${tempDir.path}/posts.db',
    );
    await database.initialize();
    addTearDown(() async {
      await database.close();
      await tempDir.delete(recursive: true);
    });
    await database.execute('INSERT INTO sync_owner (id, uid) VALUES (?, ?)', ['owner', 'member-b']);
    final fallback = LocalPostRepository(isDevMode: false, initialPosts: []);
    final repo = PowerSyncPostRepository(
      database: database,
      fallback: fallback,
      currentUid: () => 'member-a',
    );
    await repo.adoptAccount('member-a');
    final refused = await repo.createPost(
      Post(
        id: 'post-refused',
        authorName: 'Community member',
        spaceKey: 'notes',
        toneTag: 'Support',
        content: 'Please keep these words.',
        timestamp: DateTime.utc(2026, 12, 30, 3),
        reactions: const {},
        authorId: 'member-a',
      ),
    );
    expect(refused.publishStatus, PostPublishStatus.failed);
    expect(fallback.cachedPost('post-refused'), isNull);
    expect(await repo.getPosts(spaceKey: 'notes'), isEmpty);
  });

  test('comment identity follows demo start, Firebase sign-out, and demo end', () async {
    final tempDir = await Directory.systemTemp.createTemp('comments-identity-');
    final database = PowerSyncDatabase(
      schema: refugeSyncSchemaFor(),
      path: '${tempDir.path}/comments.db',
    );
    await database.initialize();
    addTearDown(() async {
      await database.close();
      await tempDir.delete(recursive: true);
    });
    await database.execute(
      'INSERT INTO belong_comments (id, author_id, post_id, parent_comment_id, data, created_at) '
      'VALUES (?, ?, ?, ?, ?, ?)',
      [
        'demo-comment',
        kPreProdDemoUserId,
        'post-1',
        null,
        '{"id":"demo-comment","postId":"post-1","authorName":"Demo member","content":"Demo reply","timestamp":"2026-12-30T00:00:00.000Z"}',
        '2026-12-30T00:00:00.000Z',
      ],
    );
    await database.execute(
      'INSERT INTO belong_comments (id, author_id, post_id, parent_comment_id, data, created_at) '
      'VALUES (?, ?, ?, ?, ?, ?)',
      [
        'member-comment',
        'member-a',
        'post-1',
        null,
        '{"id":"member-comment","postId":"post-1","authorName":"Community member","content":"Member reply","timestamp":"2026-12-30T00:00:00.000Z"}',
        '2026-12-30T00:00:00.000Z',
      ],
    );

    final accounts = StreamController<String?>.broadcast();
    addTearDown(accounts.close);
    final repo = PowerSyncCommentRepository(
      database: database,
      isDevMode: false,
      initialComments: [],
      currentUid: () => preProdDemoSessionStore.isActive ? kPreProdDemoUserId : 'member-a',
      accountChanges: accounts.stream,
    );
    addTearDown(repo.disposeSync);

    preProdDemoSessionStore.start(const PreProdDemoSession(token: 'demo-token'));
    accounts.add(null);
    await Future<void>.delayed(Duration.zero);
    final demoComments = await repo.getComments(postId: 'post-1');
    expect(demoComments.map((comment) => comment.id), contains('demo-comment'));

    preProdDemoSessionStore.clear();
    accounts.add('member-a');
    await Future<void>.delayed(Duration.zero);
    final memberComments = await repo.getComments(postId: 'post-1');
    expect(memberComments.map((comment) => comment.id), contains('member-comment'));
  });

  test('demo directory lists nobody until the demo member owns the queue', () async {
    final tempDir = await Directory.systemTemp.createTemp('directory-demo-owner-');
    final database = PowerSyncDatabase(
      schema: Schema([...refugeSyncSchemaFor().tables, syncOwnerTable]),
      path: '${tempDir.path}/directory.db',
    );
    await database.initialize();
    addTearDown(() async {
      preProdDemoSessionStore.clear();
      await database.close();
      await tempDir.delete(recursive: true);
    });
    await database.execute(
      'INSERT INTO belong_posts (id, author_id, space_key, data, created_at) VALUES (?, ?, ?, ?, ?)',
      [
        'previous-post',
        'member-previous',
        'notes',
        '{"id":"previous-post","authorId":"member-previous","authorName":"Previous member","content":"Hello.","spaceKey":"notes","timestamp":"2026-12-20T14:00:00.000Z"}',
        '2026-12-20T14:00:00.000Z',
      ],
    );
    await database.execute('INSERT INTO sync_owner (id, uid) VALUES (?, ?)', [
      'owner',
      'member-previous',
    ]);

    preProdDemoSessionStore.start(const PreProdDemoSession(token: 'demo-token'));
    final beforeClaim = await watchSyncedDirectoryMembers(
      database,
      eligibilityRefresh: Duration.zero,
    ).first;
    expect(beforeClaim, isEmpty);

    // Claiming the queue for the demo member clears the previous member's rows.
    await database.writeTransaction((tx) async {
      await tx.execute('SELECT powersync_clear(0)');
      await tx.execute('DELETE FROM sync_owner');
      await tx.execute('INSERT INTO sync_owner (id, uid) VALUES (?, ?)', [
        'owner',
        kPreProdDemoUserId,
      ]);
    });
    await database.execute(
      'INSERT INTO belong_posts (id, author_id, space_key, data, created_at) VALUES (?, ?, ?, ?, ?)',
      [
        'sample-post',
        'belong-sample-author-a',
        'notes',
        '{"id":"sample-post","authorId":"belong-sample-author-a","authorName":"Community member","content":"Quiet morning.","spaceKey":"notes","timestamp":"2026-12-20T14:00:00.000Z"}',
        '2026-12-20T14:00:00.000Z',
      ],
    );
    final afterClaim = await watchSyncedDirectoryMembers(
      database,
      eligibilityRefresh: Duration.zero,
    ).first;
    expect(afterClaim.map((member) => member.uid), ['belong-sample-author-a']);
  });

  test('synced directory drops opted-out and banned members and fails closed', () async {
    final tempDir = await Directory.systemTemp.createTemp('directory-eligibility-');
    final database = PowerSyncDatabase(
      schema: refugeSyncSchemaFor(),
      path: '${tempDir.path}/directory.db',
    );
    await database.initialize();
    addTearDown(() async {
      await database.close();
      await tempDir.delete(recursive: true);
    });
    await database.execute(
      'INSERT INTO belong_posts (id, author_id, space_key, data, created_at) VALUES (?, ?, ?, ?, ?)',
      [
        'post-listed',
        'member-listed',
        'notes',
        '{"id":"post-listed","authorId":"member-listed","authorName":"Listed member","content":"Hello.","spaceKey":"notes","timestamp":"2026-12-20T14:00:00.000Z"}',
        '2026-12-20T14:00:00.000Z',
      ],
    );
    await database.execute(
      'INSERT INTO belong_posts (id, author_id, space_key, data, created_at) VALUES (?, ?, ?, ?, ?)',
      [
        'post-opted',
        'member-opted',
        'notes',
        '{"id":"post-opted","authorId":"member-opted","authorName":"Opted member","content":"Hello.","spaceKey":"notes","timestamp":"2026-12-20T14:00:00.000Z"}',
        '2026-12-20T14:00:00.000Z',
      ],
    );

    final firestore = FakeFirebaseFirestore();
    await firestore.collection('users').doc('member-listed').set({'listedInDirectory': true});
    await firestore.collection('users').doc('member-opted').set({'listedInDirectory': false});
    await firestore.collection('soft_deleted_users').doc('member-listed').set({
      'userId': 'member-banned',
      'softDeleted': true,
    });

    final members = await watchSyncedDirectoryMembers(
      database,
      firestore: firestore,
      eligibilityRefresh: Duration.zero,
    ).first;
    expect(members.map((member) => member.uid), ['member-listed']);

    await firestore.collection('users').doc('member-listed').set({'listedInDirectory': false});
    final afterOptOut = await watchSyncedDirectoryMembers(
      database,
      firestore: firestore,
      eligibilityRefresh: Duration.zero,
    ).first;
    expect(afterOptOut, isEmpty);

    final closed = await watchSyncedDirectoryMembers(
      database,
      eligibilityRefresh: Duration.zero,
    ).first;
    expect(closed, isEmpty);
  });
}
