import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/reflections_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/post.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The reflections repository no longer carries the Appwrite TablesDB mirror.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('the reflections repository source has no Appwrite mirror', () {
    final source = File('lib/src/features/reflections/data/reflections_post_repository.dart')
        .readAsStringSync();
    expect(source, isNot(contains('package:appwrite')));
    expect(source, isNot(contains('AppwriteReflectionMirror')));
    expect(source, isNot(contains('core/appwrite/')));
    expect(source, contains('class ReflectionsPostRepository'));
  });

  test('a reflection written to Firestore is read back without any mirror', () async {
    final firestore = FakeFirebaseFirestore();
    final repo = ReflectionsPostRepository(
      isDevMode: true,
      customFirestore: firestore,
      fallback: LocalPostRepository(isDevMode: true, initialPosts: []),
    );
    await repo.createPost(
      Post(
        id: 'post-100',
        authorName: 'Fellow Member',
        spaceKey: 'prayer',
        toneTag: '[Support]',
        content: 'A quiet note from the prayer room.',
        timestamp: DateTime.utc(2026, 10, 24, 12),
        reactions: const {'pray': 1},
      ),
    );

    final fresh = ReflectionsPostRepository(
      isDevMode: true,
      customFirestore: firestore,
      fallback: LocalPostRepository(isDevMode: true, initialPosts: []),
    );
    final posts = await fresh.getPosts(spaceKey: 'prayer');
    expect(posts.single.id, 'post-100');
    expect(posts.single.content, 'A quiet note from the prayer room.');
    expect(posts.single.reactions['pray'], 1);
  });
}
