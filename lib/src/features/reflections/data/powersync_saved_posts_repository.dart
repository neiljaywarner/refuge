import 'dart:convert';

import 'package:powersync/powersync.dart';
import 'package:sqlite_async/sqlite_async.dart' show SqliteWriteContext;

import '../domain/saved_posts_repository.dart';
import 'saved_posts_fallback_journal.dart';

/// PowerSync adapter for `belong_saved_posts`.
///
/// The no-argument constructor stays on the in-memory fallback so existing
/// tests and CI need no network. [PowerSyncSavedPostsRepository.synced]
/// reads and writes the local PowerSync `belong_saved_posts` table.
class PowerSyncSavedPostsRepository implements SavedPostsRepository {
  PowerSyncSavedPostsRepository({DateTime Function()? clock})
    : _inner = InMemorySavedPostsRepository(clock: clock),
      database = null,
      _fallbackJournal = null,
      _clock = clock ?? DateTime.now;

  PowerSyncSavedPostsRepository.synced({
    required this.database,
    this._fallbackJournal,
    DateTime Function()? clock,
  }) : _inner = null,
       _clock = clock ?? DateTime.now;

  final InMemorySavedPostsRepository? _inner;
  final SavedPostsFallbackJournal? _fallbackJournal;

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
    final pending = await _reconcileFallback(owner);
    final rows = await _requireDatabase().getAll(
      'SELECT post_id FROM belong_saved_posts WHERE user_id = ?',
      [owner],
    );
    final ids = {
      for (final row in rows)
        if ((row['post_id'] as String? ?? '').trim().isNotEmpty) row['post_id']! as String,
    };
    for (final entry in pending.entries) {
      if (entry.value.isSave) {
        ids.add(entry.key);
      } else {
        ids.remove(entry.key);
      }
    }
    return ids;
  }

  @override
  Future<List<SavedPostSnapshot>> readSavedSnapshots(String uid) async {
    final inner = _inner;
    if (inner != null) return inner.readSavedSnapshots(uid);
    final owner = uid.trim();
    if (owner.isEmpty) return const [];
    final pending = await _reconcileFallback(owner);
    final rows = await _requireDatabase().getAll(
      'SELECT post_id, data, saved_at FROM belong_saved_posts WHERE user_id = ?',
      [owner],
    );
    final snapshots = <String, SavedPostSnapshot>{
      for (final row in rows)
        if ((row['post_id'] as String? ?? '').isNotEmpty)
          row['post_id']! as String: _snapshotFromRow(row),
    };
    for (final entry in pending.entries) {
      if (entry.value.isSave) {
        final data = entry.value.data ?? const <String, dynamic>{};
        snapshots[entry.key] = SavedPostSnapshot(
          postId: entry.key,
          data: {...data, 'id': data['id'] ?? entry.key, 'isSaved': true},
          savedAt: readSavedAt(data['savedAt']),
        );
      } else {
        snapshots.remove(entry.key);
      }
    }
    return snapshots.values.toList(growable: false);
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
    if (owner.isEmpty || postId.trim().isEmpty) return;
    await _reconcileFallback(owner);
    await _saveToDatabase(owner, postId, data);
  }

  @override
  Future<void> remove({required String uid, required String postId}) async {
    final inner = _inner;
    if (inner != null) return inner.remove(uid: uid, postId: postId);
    final owner = uid.trim();
    if (owner.isEmpty || postId.trim().isEmpty) return;
    await _reconcileFallback(owner);
    await _removeFromDatabase(owner, postId);
  }

  Future<Map<String, SavedPostsFallbackEntry>> _reconcileFallback(String owner) async {
    final journal = _fallbackJournal;
    if (journal == null) return const {};
    return journal.reconcile(
      uid: owner,
      onSave: (postId, data) => _saveToDatabase(owner, postId, data),
      onRemove: (postId) => _removeFromDatabase(owner, postId),
    );
  }

  Future<bool> _claimQueueOwnerIfTracked(SqliteWriteContext tx, String owner) async {
    String? queueOwner;
    var hasSyncOwnerTable = true;
    try {
      queueOwner = (await tx.getOptional('SELECT uid FROM sync_owner'))?['uid'] as String?;
    } catch (_) {
      hasSyncOwnerTable = false;
    }
    if (queueOwner != null && queueOwner != owner) return false;
    if (hasSyncOwnerTable && queueOwner == null) {
      await tx.execute('DELETE FROM sync_owner');
      await tx.execute('INSERT INTO sync_owner (id, uid) VALUES (?, ?)', ['owner', owner]);
    }
    return true;
  }

  Future<bool> _saveToDatabase(String owner, String postId, Map<String, dynamic> data) {
    final id = rowId(owner, postId);
    return _requireDatabase().writeTransaction((tx) async {
      if (!await _claimQueueOwnerIfTracked(tx, owner)) return false;
      final row = await tx.getOptional(
        'SELECT post_id, data, saved_at FROM belong_saved_posts '
        'WHERE user_id = ? AND post_id = ?',
        [owner, postId],
      );
      final existing = row == null ? const <String, dynamic>{} : _decodeData(row['data']);
      final savedAt = readSavedAt(data['savedAt']) ?? _clock().toUtc();
      final stored = <String, dynamic>{
        ...existing,
        ...data,
        'id': postId,
        'isSaved': true,
        'savedAt': savedAt.toIso8601String(),
      };
      await tx.execute(
        'INSERT OR REPLACE INTO belong_saved_posts (id, user_id, post_id, data, saved_at) '
        'VALUES (?, ?, ?, ?, ?)',
        [id, owner, postId, jsonEncode(stored), savedAt.toIso8601String()],
      );
      return true;
    });
  }

  Future<bool> _removeFromDatabase(String owner, String postId) =>
      _requireDatabase().writeTransaction((tx) async {
        if (!await _claimQueueOwnerIfTracked(tx, owner)) return false;
        await tx.execute('DELETE FROM belong_saved_posts WHERE user_id = ? AND post_id = ?', [
          owner,
          postId,
        ]);
        return true;
      });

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
