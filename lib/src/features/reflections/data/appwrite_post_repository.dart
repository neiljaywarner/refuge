/// Compatibility barrel for the old vendor-named reflections repository.
///
/// The implementation moved to `reflections_post_repository.dart`
/// ([ReflectionsPostRepository]). This file only keeps existing imports
/// compiling until the follow-up points them at the new file and deletes it.
library;

import '../domain/post.dart';

export 'reflections_post_repository.dart';

import 'reflections_post_repository.dart';

/// Old name of [ReflectionsPostRepository].
@Deprecated('Use ReflectionsPostRepository from reflections_post_repository.dart.')
typedef AppwritePostRepository = ReflectionsPostRepository;

/// Old Appwrite mirror contract. The mirror is removed and nothing calls it.
///
/// Kept only so existing tests that declare a fake mirror still compile.
@Deprecated('The Appwrite reflection mirror is removed.')
abstract class ReflectionMirror {
  Future<void> upsertPost(Post post);
  Future<void> incrementReaction({required String postId, required String column});
  Future<List<Post>> listPosts({required String spaceKey});
  Stream<Post> watchPosts({required String spaceKey});
  Future<void> upsertDigest({
    required String spaceKey,
    required String summary,
    required int reflectionCount,
    required int affirmationCount,
  });
}
