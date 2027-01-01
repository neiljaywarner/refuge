import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:shared_preferences/shared_preferences.dart';

import 'saved_posts_journal_lock_stub.dart'
    if (dart.library.js_interop) 'saved_posts_journal_lock_web.dart';

/// Scoped [SharedPreferences] key holding fallback bookmark mutations recorded
/// while PowerSync was requested without a bound SQLite database (#1212).
String savedPostsFallbackJournalKey(String uid) =>
    'belong_saved_posts_fallback_journal_v1_${Uri.encodeComponent(uid.trim())}';

/// One latest fallback mutation for a `(uid, postId)` pair.
class const SavedPostsFallbackEntry({
  required final bool isSave,
  final Map<String, dynamic>? data,
  final String? revision,
});

/// Durable per-member replay journal for Saved Posts mutations made while
/// PowerSync fell back to Firestore without a bound SQLite database (#1212).
///
/// Reconciling these entries before reading or writing SQLite ensures a
/// bookmark removed during fallback cannot return when SQLite is bound again.
class SavedPostsFallbackJournal {
  SavedPostsFallbackJournal({@visibleForTesting this.prefsProvider});

  static final String _instanceId = Random().nextInt(1 << 30).toRadixString(36);
  int _revisionCounter = 0;

  @visibleForTesting
  final Future<SharedPreferences?> Function()? prefsProvider;
  final Map<String, Future<void>> _inFlight = {};

  /// Drops in-memory serialization chains between tests.
  void resetInFlight() => _inFlight.clear();

  /// Records a fallback save for `(uid, postId)`, superseding any older entry.
  Future<void> recordSave({
    required String uid,
    required String postId,
    required Map<String, dynamic> data,
  }) async {
    final owner = uid.trim();
    if (owner.isEmpty || postId.trim().isEmpty) return;
    await _serialize(owner, () async {
      final prefs = await _loadFreshPrefs();
      if (prefs == null) {
        throw StateError(
          'SharedPreferences is unavailable; could not record fallback save for $postId.',
        );
      }
      final key = savedPostsFallbackJournalKey(owner);
      final entries = _decode(prefs.getString(key));
      entries[postId] = SavedPostsFallbackEntry(
        isSave: true,
        data: Map<String, dynamic>.from(data),
        revision: _nextRevision(),
      );
      await _writeEntries(prefs, key, entries);
    });
  }

  /// Records a fallback removal for `(uid, postId)`, superseding any older entry.
  Future<void> recordRemove({required String uid, required String postId}) async {
    final owner = uid.trim();
    if (owner.isEmpty || postId.trim().isEmpty) return;
    await _serialize(owner, () async {
      final prefs = await _loadFreshPrefs();
      if (prefs == null) {
        throw StateError(
          'SharedPreferences is unavailable; could not record fallback removal for $postId.',
        );
      }
      final key = savedPostsFallbackJournalKey(owner);
      final entries = _decode(prefs.getString(key));
      entries[postId] = SavedPostsFallbackEntry(isSave: false, revision: _nextRevision());
      await _writeEntries(prefs, key, entries);
    });
  }

  /// Replays any durable fallback mutations for [uid] into SQLite and clears
  /// every entry whose callback returns `true`.
  ///
  /// Returns any entries that remained unapplied (for example when another
  /// member temporarily owns the PowerSync upload queue) so callers can still
  /// hide removed rows from the current read.
  Future<Map<String, SavedPostsFallbackEntry>> reconcile({
    required String uid,
    required Future<bool> Function(String postId, Map<String, dynamic> data) onSave,
    required Future<bool> Function(String postId) onRemove,
  }) async {
    final owner = uid.trim();
    if (owner.isEmpty) return const {};
    var remaining = const <String, SavedPostsFallbackEntry>{};
    await _serialize(owner, () async {
      final prefs = await _loadFreshPrefs();
      if (prefs == null) return;
      final key = savedPostsFallbackJournalKey(owner);
      final pending = await _reconcileLoaded(
        prefs: prefs,
        key: key,
        onSave: onSave,
        onRemove: onRemove,
      );
      remaining = Map<String, SavedPostsFallbackEntry>.unmodifiable(pending);
    });
    return remaining;
  }

  /// Reconciles pending fallback entries for [uid], then runs [apply] for
  /// [postId] inside the same per-member serialization chain.
  ///
  /// When [apply] returns `true`, any stale pending entry for `(uid, postId)`
  /// that has not been superseded by another tab is removed so it cannot
  /// resurrect or overwrite the applied write. When [apply] returns `false`,
  /// [fallbackEntry] is merged into the latest on-disk journal and persisted
  /// so reads reflect it immediately and a later reconcile replays it once the
  /// database accepts it.
  ///
  /// Returns `true` when the mutation was either applied to SQLite or durably
  /// persisted in the journal, and `false` when [SharedPreferences] was
  /// unavailable and [apply] returned `false`. Throws [StateError] when
  /// persisting to [SharedPreferences] fails (`setString` or `remove` returns
  /// `false`).
  Future<bool> applyMutation({
    required String uid,
    required String postId,
    required SavedPostsFallbackEntry fallbackEntry,
    required Future<bool> Function(String postId, Map<String, dynamic> data) onReconcileSave,
    required Future<bool> Function(String postId) onReconcileRemove,
    required Future<bool> Function() apply,
  }) async {
    final owner = uid.trim();
    if (owner.isEmpty || postId.trim().isEmpty) return true;
    var preserved = false;
    await _serialize(owner, () async {
      final prefs = await _loadFreshPrefs();
      if (prefs == null) {
        preserved = await apply();
        return;
      }
      final key = savedPostsFallbackJournalKey(owner);
      final pending = await _reconcileLoaded(
        prefs: prefs,
        key: key,
        onSave: onReconcileSave,
        onRemove: onReconcileRemove,
      );
      final baselineForPost = pending[postId];
      final applied = await apply();
      await prefs.reload();
      final latest = _decode(prefs.getString(key));
      var shouldWrite = false;
      if (applied) {
        if (latest.containsKey(postId) && _entriesMatch(latest[postId], baselineForPost)) {
          latest.remove(postId);
          shouldWrite = true;
        }
      } else {
        latest[postId] = SavedPostsFallbackEntry(
          isSave: fallbackEntry.isSave,
          data: fallbackEntry.data == null ? null : Map<String, dynamic>.from(fallbackEntry.data!),
          revision: _nextRevision(),
        );
        shouldWrite = true;
      }
      if (shouldWrite) {
        await _writeEntries(prefs, key, latest);
      }
      preserved = true;
    });
    return preserved;
  }

  Future<Map<String, SavedPostsFallbackEntry>> _reconcileLoaded({
    required SharedPreferences prefs,
    required String key,
    required Future<bool> Function(String postId, Map<String, dynamic> data) onSave,
    required Future<bool> Function(String postId) onRemove,
  }) async {
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return <String, SavedPostsFallbackEntry>{};
    final entries = _decode(raw);
    if (entries.isEmpty) {
      await _writeEntries(prefs, key, const <String, SavedPostsFallbackEntry>{});
      return <String, SavedPostsFallbackEntry>{};
    }
    final appliedEntries = <String, SavedPostsFallbackEntry>{};
    try {
      for (final entry in entries.entries) {
        final applied = entry.value.isSave
            ? await onSave(entry.key, entry.value.data ?? const <String, dynamic>{})
            : await onRemove(entry.key);
        if (applied) {
          appliedEntries[entry.key] = entry.value;
        }
      }
    } finally {
      if (appliedEntries.isNotEmpty) {
        await _mergeAndPersistApplied(prefs, key, appliedEntries);
      }
    }
    if (appliedEntries.isEmpty) {
      await prefs.reload();
    }
    return _decode(prefs.getString(key));
  }

  Future<void> _mergeAndPersistApplied(
    SharedPreferences prefs,
    String key,
    Map<String, SavedPostsFallbackEntry> appliedEntries,
  ) async {
    await prefs.reload();
    final latest = _decode(prefs.getString(key));
    var changed = false;
    for (final applied in appliedEntries.entries) {
      if (latest.containsKey(applied.key) && _entriesMatch(latest[applied.key], applied.value)) {
        latest.remove(applied.key);
        changed = true;
      }
    }
    if (changed) {
      await _writeEntries(prefs, key, latest);
    }
  }

  Future<void> _writeEntries(
    SharedPreferences prefs,
    String key,
    Map<String, SavedPostsFallbackEntry> pending,
  ) async {
    final ok = pending.isEmpty
        ? await prefs.remove(key)
        : await prefs.setString(key, _encode(pending));
    if (!ok) {
      throw StateError('Failed to persist Saved Posts fallback journal for key $key.');
    }
  }

  Future<void> _serialize(String owner, Future<void> Function() action) {
    final previous = _inFlight[owner] ?? Future<void>.value();
    final lockName = 'belong_saved_posts_journal_${Uri.encodeComponent(owner)}';
    final next = previous.catchError((_) {}).then((_) => withCrossTabJournalLock(lockName, action));
    final tracked = next.whenComplete(() {
      if (identical(_inFlight[owner], next)) {
        _inFlight.remove(owner);
      }
    });
    _inFlight[owner] = next;
    return tracked;
  }

  Future<SharedPreferences?> _loadFreshPrefs() async {
    final provider = prefsProvider;
    final prefs = await (provider != null ? provider() : _safePrefs());
    if (prefs == null) return null;
    await prefs.reload();
    return prefs;
  }

  Future<SharedPreferences?> _safePrefs() {
    final result = Completer<SharedPreferences?>();
    runZonedGuarded(
      () async {
        try {
          final prefs = await SharedPreferences.getInstance();
          if (!result.isCompleted) result.complete(prefs);
        } catch (_) {
          if (!result.isCompleted) result.complete(null);
        }
      },
      (Object error, StackTrace stack) {
        if (!result.isCompleted) result.complete(null);
      },
    );
    return result.future;
  }

  String _nextRevision() =>
      '${DateTime.now().microsecondsSinceEpoch}-$_instanceId-${++_revisionCounter}';

  bool _entriesMatch(SavedPostsFallbackEntry? a, SavedPostsFallbackEntry? b) {
    if (a == null && b == null) return true;
    if (a == null || b == null) return false;
    if (a.revision != null || b.revision != null) return a.revision == b.revision;
    if (a.isSave != b.isSave) return false;
    return _encodeValue(a.data) == _encodeValue(b.data);
  }

  String _encodeValue(Object? value) => jsonEncode(
    value,
    toEncodable: (item) => item is DateTime ? item.toUtc().toIso8601String() : item.toString(),
  );

  Map<String, SavedPostsFallbackEntry> _decode(String? raw) {
    if (raw == null || raw.isEmpty) return <String, SavedPostsFallbackEntry>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return <String, SavedPostsFallbackEntry>{};
      final result = <String, SavedPostsFallbackEntry>{};
      for (final entry in decoded.entries) {
        final postId = entry.key;
        final value = entry.value;
        if (postId is! String || postId.trim().isEmpty || value is! Map) continue;
        final op = value['op'];
        final rawRev = value['rev'];
        final revision = rawRev is String && rawRev.isNotEmpty ? rawRev : null;
        if (op == 'remove') {
          result[postId] = SavedPostsFallbackEntry(isSave: false, revision: revision);
        } else if (op == 'save') {
          final rawData = value['data'];
          result[postId] = SavedPostsFallbackEntry(
            isSave: true,
            data: rawData is Map ? Map<String, dynamic>.from(rawData) : const <String, dynamic>{},
            revision: revision,
          );
        }
      }
      return result;
    } on FormatException {
      return <String, SavedPostsFallbackEntry>{};
    }
  }

  String _encode(Map<String, SavedPostsFallbackEntry> entries) => _encodeValue({
    for (final entry in entries.entries)
      entry.key: <String, dynamic>{
        'op': entry.value.isSave ? 'save' : 'remove',
        if (entry.value.isSave) 'data': entry.value.data ?? const <String, dynamic>{},
        if (entry.value.revision != null) 'rev': entry.value.revision,
      },
  });
}
