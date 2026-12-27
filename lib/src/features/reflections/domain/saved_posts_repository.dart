/// One private Save for Later bookmark, independent of the backing store.
class const SavedPostSnapshot({
  required final String postId,
  required final Map<String, dynamic> data,
  final DateTime? savedAt,
});

/// Three aggregates `belong-qa` can compare before flipping backends.
class const SavedPostsChecksum({
  required final int savedCount,
  required final int distinctPosts,
  final DateTime? latestSavedAt,
}) {
  /// True when all three aggregates match [other].
  ///
  /// Non-null [latestSavedAt] values compare with [DateTime.isAtSameMomentAs]
  /// so UTC and local representations of the same instant pass parity checks.
  /// Null matches only null.
  bool matches(SavedPostsChecksum other) {
    final left = latestSavedAt;
    final right = other.latestSavedAt;
    final sameInstant = switch ((left, right)) {
      (null, null) => true,
      (final DateTime a, final DateTime b) => a.isAtSameMomentAs(b),
      _ => false,
    };
    return savedCount == other.savedCount && distinctPosts == other.distinctPosts && sameInstant;
  }
}

/// Builds the 3-aggregate checksum used for Firestore vs PowerSync parity.
SavedPostsChecksum checksumSavedPosts(Iterable<SavedPostSnapshot> snapshots) {
  final posts = <String>{};
  var savedCount = 0;
  DateTime? latestSavedAt;
  for (final snapshot in snapshots) {
    savedCount += 1;
    if (snapshot.postId.trim().isNotEmpty) posts.add(snapshot.postId);
    final savedAt = snapshot.savedAt;
    if (savedAt != null && (latestSavedAt == null || savedAt.isAfter(latestSavedAt))) {
      latestSavedAt = savedAt;
    }
  }
  return .new(savedCount: savedCount, distinctPosts: posts.length, latestSavedAt: latestSavedAt);
}

/// Parses a stored `savedAt` value into UTC when possible.
DateTime? readSavedAt(Object? raw) => switch (raw) {
  final DateTime value => value.toUtc(),
  final String value => DateTime.tryParse(value)?.toUtc(),
  _ => null,
};

/// Tenant-neutral read/save/remove boundary for private Save for Later bookmarks.
abstract interface class SavedPostsRepository {
  Future<Set<String>> readSavedIds(String uid);

  Future<List<SavedPostSnapshot>> readSavedSnapshots(String uid);

  Future<void> save({
    required String uid,
    required String postId,
    required Map<String, dynamic> data,
  });

  Future<void> remove({required String uid, required String postId});

  Future<SavedPostsChecksum> aggregateChecksum(String uid);
}

/// Deterministic in-memory adapter used by tests and the PowerSync stub.
class InMemorySavedPostsRepository implements SavedPostsRepository {
  InMemorySavedPostsRepository({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Map<String, Map<String, SavedPostSnapshot>> _byUid = {};

  Map<String, SavedPostSnapshot> _bucket(String uid) => _byUid.putIfAbsent(uid, () => {});

  @override
  Future<Set<String>> readSavedIds(String uid) async => _byUid[uid]?.keys.toSet() ?? <String>{};

  @override
  Future<List<SavedPostSnapshot>> readSavedSnapshots(String uid) async =>
      _byUid[uid]?.values.toList(growable: false) ?? const [];

  @override
  Future<void> save({
    required String uid,
    required String postId,
    required Map<String, dynamic> data,
  }) async {
    if (uid.trim().isEmpty || postId.trim().isEmpty) return;
    final existing = _byUid[uid]?[postId]?.data ?? const <String, dynamic>{};
    final savedAt =
        readSavedAt(data['savedAt']) ?? readSavedAt(existing['savedAt']) ?? _clock().toUtc();
    final stored = <String, dynamic>{
      ...existing,
      ...data,
      'id': postId,
      'isSaved': true,
      'savedAt': savedAt.toIso8601String(),
    };
    _bucket(uid)[postId] = SavedPostSnapshot(postId: postId, data: stored, savedAt: savedAt);
  }

  @override
  Future<void> remove({required String uid, required String postId}) async =>
      _byUid[uid]?.remove(postId);

  @override
  Future<SavedPostsChecksum> aggregateChecksum(String uid) async =>
      checksumSavedPosts(await readSavedSnapshots(uid));
}
