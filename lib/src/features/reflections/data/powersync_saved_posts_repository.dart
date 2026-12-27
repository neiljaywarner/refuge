import 'dart:convert';

import 'package:powersync/powersync.dart';

import '../domain/saved_posts_repository.dart';

/// PowerSync adapter for `belong_saved_posts`.
///
/// The no-argument constructor stays on the in-memory fallback so existing
/// tests and CI need no network. [PowerSyncSavedPostsRepository.synced]
/// reads and writes the local PowerSync `belong_saved_posts` table.
class PowerSyncSavedPostsRepository implements SavedPostsRepository {
  PowerSyncSavedPostsRepository({DateTime Function()? clock})
    : _inner = InMemorySavedPostsRepository(clock: clock),
      database = null,
      _clock = clock ?? DateTime.now;

  PowerSyncSavedPostsRepository.synced({required this.database, DateTime Function()? clock})
    : _inner = null,
      _clock = clock ?? DateTime.now;

  final InMemorySavedPostsRepository? _inner;

  /// Injected local store. `null` keeps the in-memory fallback.
  final PowerSyncDatabase? database;
  final DateTime Function() _clock;

  /// True when reads and writes go through the injected PowerSync database.
  bool get usesLocalSyncStore => database != null;

  /// Collision-safe PowerSync row key. Encoding keeps `|` inside either
  /// component from making `('a', 'b|c')` share an id with `('a|b', 'c')`.
  static String rowId(String uid, String postId) =>
      '${Uri.encodeComponent(uid)}|${Uri.encodeComponent(postId)}';

  @override
  Future<Set<String>> readSavedIds(String uid) async {
    final inner = _inner;
    if (inner != null) return inner.readSavedIds(uid);
    final owner = uid.trim();
    if (owner.isEmpty) return <String>{};
    final rows = await _requireDatabase().getAll(
      'SELECT post_id FROM belong_saved_posts WHERE user_id = ?',
      [owner],
    );
    return {
      for (final row in rows)
        if ((row['post_id'] as String? ?? '').trim().isNotEmpty) row['post_id']! as String,
    };
  }

  @override
  Future<List<SavedPostSnapshot>> readSavedSnapshots(String uid) async {
    final inner = _inner;
    if (inner != null) return inner.readSavedSnapshots(uid);
    final owner = uid.trim();
    if (owner.isEmpty) return const [];
    final rows = await _requireDatabase().getAll(
      'SELECT post_id, data, saved_at FROM belong_saved_posts WHERE user_id = ?',
      [owner],
    );
    return [for (final row in rows) _snapshotFromRow(row)];
  }

  @override
  Future<void> save({
    required String uid,
    required String postId,
    required Map<String, dynamic> data,
  }) async {
    final inner = _inner;
    if (inner != null) return inner.save(uid: uid, postId: postId, data: data);
    final owner = uid.trim();
    final post = postId.trim();
    if (owner.isEmpty || post.isEmpty) return;
    final id = rowId(owner, post);
    await _requireDatabase().writeTransaction((tx) async {
      final row = await tx.getOptional(
        'SELECT post_id, data, saved_at FROM belong_saved_posts '
        'WHERE user_id = ? AND post_id = ?',
        [owner, post],
      );
      final existing = row == null ? const <String, dynamic>{} : _decodeData(row['data']);
      final savedAt = readSavedAt(data['savedAt']) ?? _clock().toUtc();
      final stored = <String, dynamic>{
        ...existing,
        ...data,
        'id': post,
        'isSaved': true,
        'savedAt': savedAt.toIso8601String(),
      };
      await tx.execute(
        'INSERT OR REPLACE INTO belong_saved_posts (id, user_id, post_id, data, saved_at) '
        'VALUES (?, ?, ?, ?, ?)',
        [id, owner, post, jsonEncode(stored), savedAt.toIso8601String()],
      );
    });
  }

  @override
  Future<void> remove({required String uid, required String postId}) async {
    final inner = _inner;
    if (inner != null) return inner.remove(uid: uid, postId: postId);
    final owner = uid.trim();
    final post = postId.trim();
    if (owner.isEmpty || post.isEmpty) return;
    await _requireDatabase().execute(
      'DELETE FROM belong_saved_posts WHERE user_id = ? AND post_id = ?',
      [owner, post],
    );
  }

  @override
  Future<SavedPostsChecksum> aggregateChecksum(String uid) async =>
      checksumSavedPosts(await readSavedSnapshots(uid));

  PowerSyncDatabase _requireDatabase() =>
      database ?? (throw StateError('PowerSync database is unavailable for belong_saved_posts'));

  SavedPostSnapshot _snapshotFromRow(Map<String, Object?> row) {
    final postId = (row['post_id'] as String?) ?? '';
    final data = _decodeData(row['data']);
    return SavedPostSnapshot(
      postId: postId,
      data: {...data, 'id': data['id'] ?? postId, 'isSaved': true},
      savedAt: readSavedAt(row['saved_at']) ?? readSavedAt(data['savedAt']),
    );
  }

  Map<String, dynamic> _decodeData(Object? raw) {
    if (raw is! String || raw.isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : <String, dynamic>{};
    } on FormatException {
      return <String, dynamic>{};
    }
  }
}
