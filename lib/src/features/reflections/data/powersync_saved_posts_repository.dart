import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:powersync/powersync.dart';
import 'package:sqlite_async/sqlite_async.dart' show SqliteWriteContext;

import '../domain/saved_posts_repository.dart';
import 'saved_posts_fallback_journal.dart';

enum _RemoveOutcome { applied, deferredUntilSync, rejectedByQueueOwner }

/// Returns true when the JSON returned by `SELECT powersync_offline_sync_status()`
/// reports a completed full sync in its `priority_status` array.
@visibleForTesting
bool hasFullSyncCompletedFromStatusJson(String raw) {
  final decoded = jsonDecode(raw);
  if (decoded is! Map) return false;
  final priorities = decoded['priority_status'];
  if (priorities is! List) return false;
  for (final entry in priorities) {
    if (entry is! Map) continue;
    if (entry['priority'] == StreamPriority.fullSyncPriority.priorityNumber) {
      return entry['has_synced'] == true || entry['last_synced_at'] != null;
    }
  }
  return false;
}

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
      _hasInitialSyncCompleted = null,
      _clock = clock ?? DateTime.now;

  PowerSyncSavedPostsRepository.synced({
    required this.database,
    this._fallbackJournal,
    @visibleForTesting this._hasInitialSyncCompleted,
    DateTime Function()? clock,
  }) : _inner = null,
       _clock = clock ?? DateTime.now;

  final InMemorySavedPostsRepository? _inner;
  final SavedPostsFallbackJournal? _fallbackJournal;
  final bool Function()? _hasInitialSyncCompleted;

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
    final normalized = _normalizeSavedData(postId, data);
    final journal = _fallbackJournal;
    if (journal != null) {
      final preserved = await journal.applyMutation(
        uid: owner,
        postId: postId,
        fallbackEntry: SavedPostsFallbackEntry(isSave: true, data: normalized),
        onReconcileSave: (id, entryData) => _saveToDatabase(owner, id, entryData),
        onReconcileRemove: (id) async => await _removeFromDatabase(owner, id) == .applied,
        apply: () => _saveToDatabase(owner, postId, normalized),
      );
      if (!preserved) {
        throw StateError(
          'PowerSync queue is owned by another member; could not persist bookmark save for $postId.',
        );
      }
      return;
    }
    final saved = await _saveToDatabase(owner, postId, normalized);
    if (!saved) {
      throw StateError(
        'PowerSync queue is owned by another member; bookmark save for $postId was rejected.',
      );
    }
  }

  @override
  Future<void> remove({required String uid, required String postId}) async {
    final inner = _inner;
    if (inner != null) return inner.remove(uid: uid, postId: postId);
    final owner = uid.trim();
    if (owner.isEmpty || postId.trim().isEmpty) return;
    final journal = _fallbackJournal;
    if (journal != null) {
      var outcome = _RemoveOutcome.applied;
      final preserved = await journal.applyMutation(
        uid: owner,
        postId: postId,
        fallbackEntry: const SavedPostsFallbackEntry(isSave: false),
        onReconcileSave: (id, entryData) => _saveToDatabase(owner, id, entryData),
        onReconcileRemove: (id) async => await _removeFromDatabase(owner, id) == .applied,
        apply: () async {
          outcome = await _removeFromDatabase(owner, postId);
          return outcome == .applied;
        },
      );
      if (!preserved) {
        final reason = outcome == .rejectedByQueueOwner
            ? 'PowerSync queue is owned by another member'
            : 'initial PowerSync sync has not completed';
        throw StateError('$reason; could not persist bookmark removal for $postId.');
      }
      return;
    }
    final outcome = await _removeFromDatabase(owner, postId);
    if (outcome == .rejectedByQueueOwner) {
      throw StateError(
        'PowerSync queue is owned by another member; bookmark removal for $postId was rejected.',
      );
    }
  }

  Future<Map<String, SavedPostsFallbackEntry>> _reconcileFallback(String owner) async {
    final journal = _fallbackJournal;
    if (journal == null) return const {};
    return journal.reconcile(
      uid: owner,
      onSave: (postId, data) => _saveToDatabase(owner, postId, data),
      onRemove: (postId) async => await _removeFromDatabase(owner, postId) == .applied,
    );
  }

  Map<String, dynamic> _normalizeSavedData(String postId, Map<String, dynamic> data) {
    final savedAt = readSavedAt(data['savedAt']) ?? _clock().toUtc();
    return <String, dynamic>{
      ...data,
      'id': postId,
      'isSaved': true,
      'savedAt': savedAt.toIso8601String(),
    };
  }

  bool get _isLocalOnlySavedPostsTable => _requireDatabase().schema.tables.any(
    (table) => table.name == 'belong_saved_posts' && table.localOnly,
  );

  Future<bool> _isInitialSyncComplete(SqliteWriteContext tx) async {
    final override = _hasInitialSyncCompleted;
    if (override != null) return override();
    try {
      final row = await tx.getOptional('SELECT powersync_offline_sync_status() AS r');
      final raw = row?['r'];
      if (raw is String && raw.isNotEmpty) {
        return hasFullSyncCompletedFromStatusJson(raw);
      }
    } catch (_) {
      // Fall back to currentStatus when the SQLite status helper is unavailable.
    }
    return _requireDatabase().currentStatus.hasSynced == true;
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

  Future<_RemoveOutcome> _removeFromDatabase(String owner, String postId) =>
      _requireDatabase().writeTransaction((tx) async {
        if (!await _claimQueueOwnerIfTracked(tx, owner)) {
          return .rejectedByQueueOwner;
        }
        final existing = await tx.getOptional(
          'SELECT 1 FROM belong_saved_posts WHERE user_id = ? AND post_id = ? LIMIT 1',
          [owner, postId],
        );
        if (existing != null) {
          await tx.execute('DELETE FROM belong_saved_posts WHERE user_id = ? AND post_id = ?', [
            owner,
            postId,
          ]);
          return .applied;
        }
        if (_isLocalOnlySavedPostsTable || await _isInitialSyncComplete(tx)) {
          return .applied;
        }
        return .deferredUntilSync;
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
