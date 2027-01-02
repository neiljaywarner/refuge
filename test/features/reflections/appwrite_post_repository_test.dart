import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/auth/data/auth_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/data/feature_voting_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/post_repository_factory.dart';
import 'package:refuge4serverpod/src/features/reflections/data/reflections_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/post.dart';
import 'package:shared_preferences/shared_preferences.dart';

Post _note({
  required String id,
  required String spaceKey,
  required String content,
  Map<String, int> reactions = const {},
}) => Post(
  id: id,
  authorName: 'Fellow Member',
  spaceKey: spaceKey,
  toneTag: '[Support]',
  content: content,
  timestamp: DateTime.utc(2026, 10, 24, 12),
  reactions: reactions,
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('auth stays on Firebase for the reflections repository', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(authBackendTargetProvider), BackendTarget.firebase);
    expect(container.read(featureVotingBackendTargetProvider), BackendTarget.firebase);
  });

  test('the default reflections repository is ReflectionsPostRepository on Firestore', () {
    final repo = PostRepositoryFactory.create();
    expect(repo, isA<ReflectionsPostRepository>());
    expect((repo as ReflectionsPostRepository).mirrorsReflections, isFalse);
    expect(repo.collectionName, 'reflections_dev');
  });

  test('createPost stores the reflection in Firestore and keeps the local copy', () async {
    final firestore = FakeFirebaseFirestore();
    final repo = ReflectionsPostRepository(
      isDevMode: false,
      customFirestore: firestore,
      fallback: LocalPostRepository(isDevMode: false),
    );
    final created = await repo.createPost(
      _note(id: 'post-100', spaceKey: 'prayer', content: 'A quiet note.', reactions: {'pray': 1}),
    );

    expect(created.id, 'post-100');
    expect(created.publishStatus, PostPublishStatus.confirmed);
    final stored = await firestore.collection('reflections').doc('post-100').get();
    expect(stored.data()?['content'], 'A quiet note.');
    expect(repo.isLiveConnected, isTrue);
    final feed = await repo.getPosts(spaceKey: 'prayer');
    expect(feed.map((post) => post.id), contains('post-100'));
  });

  test('addReaction increments the Firestore count and the local count', () async {
    final firestore = FakeFirebaseFirestore();
    final repo = ReflectionsPostRepository(
      isDevMode: false,
      customFirestore: firestore,
      fallback: LocalPostRepository(isDevMode: false),
    );
    await repo.createPost(
      _note(id: 'post-200', spaceKey: 'study', content: 'Holding this gently.'),
    );

    await repo.addReaction(postId: 'post-200', reactionType: 'peace');

    final stored = await firestore.collection('reflections').doc('post-200').get();
    expect((stored.data()?['reactions'] as Map)['peace'], 1);
    final feed = await repo.getPosts(spaceKey: 'study');
    expect(feed.singleWhere((post) => post.id == 'post-200').reactions['peace'], 1);
  });

  test('quiet digest is computed from the Firestore reflections', () async {
    final firestore = FakeFirebaseFirestore();
    final repo = ReflectionsPostRepository(
      isDevMode: false,
      customFirestore: firestore,
      fallback: LocalPostRepository(isDevMode: false),
    );
    await repo.createPost(
      _note(
        id: 'post-300',
        spaceKey: 'announcements',
        content: 'Welcome in.',
        reactions: {'peace': 2},
      ),
    );

    final digest = await repo.getQuietDigest(spaceKey: 'announcements');

    expect(digest, contains('1 reflections'));
    expect(digest, contains('2 care affirmations'));
  });

  test('a passed mirror is ignored and never marks the repository as mirroring', () async {
    final repo = ReflectionsPostRepository(
      isDevMode: true,
      fallback: LocalPostRepository(isDevMode: true, initialPosts: []),
      mirror: Object(),
    );
    expect(repo.mirrorsReflections, isFalse);
    expect(await repo.getPosts(spaceKey: 'prayer'), isEmpty);
  });
}
