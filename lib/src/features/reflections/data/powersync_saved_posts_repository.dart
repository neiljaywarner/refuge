import '../domain/saved_posts_repository.dart';

/// PowerSync-ready placeholder for `users/{uid}/saved_posts`.
///
/// Holds the same contract as [FirestoreSavedPostsRepository] in memory.
/// No sync client and no vendor package are imported in this slice.
/// Target table later: `belong_saved_posts(user_id, post_id)`.
class PowerSyncSavedPostsRepository implements SavedPostsRepository {
  PowerSyncSavedPostsRepository({DateTime Function()? clock})
    : _inner = InMemorySavedPostsRepository(clock: clock);

  final InMemorySavedPostsRepository _inner;

  @override
  Future<Set<String>> readSavedIds(String uid) => _inner.readSavedIds(uid);

  @override
  Future<List<SavedPostSnapshot>> readSavedSnapshots(String uid) => _inner.readSavedSnapshots(uid);

  @override
  Future<void> save({
    required String uid,
    required String postId,
    required Map<String, dynamic> data,
  }) => _inner.save(uid: uid, postId: postId, data: data);

  @override
  Future<void> remove({required String uid, required String postId}) =>
      _inner.remove(uid: uid, postId: postId);

  @override
  Future<SavedPostsChecksum> aggregateChecksum(String uid) => _inner.aggregateChecksum(uid);
}
