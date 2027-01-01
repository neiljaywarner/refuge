import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Scoped [SharedPreferences] key holding fallback bookmark mutations recorded
/// while PowerSync was requested without a bound SQLite database (#1212).
String savedPostsFallbackJournalKey(String uid) =>
    'belong_saved_posts_fallback_journal_v1_${Uri.encodeComponent(uid.trim())}';

/// One latest fallback mutation for a `(uid, postId)` pair.
class const SavedPostsFallbackEntry({required final bool isSave, final Map<String, dynamic>? data});

/// Durable per-member replay journal for Saved Posts mutations made while
/// PowerSync fell back to Firestore without a bound SQLite database (#1212).
///
/// Reconciling these entries before reading or writing SQLite ensures a
/// bookmark removed during fallback cannot return when SQLite is bound again.
class SavedPostsFallbackJournal {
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
      final prefs = await _safePrefs();
      if (prefs == null) return;
      final key = savedPostsFallbackJournalKey(owner);
      final entries = _decode(prefs.getString(key));
      entries[postId] = SavedPostsFallbackEntry(
        isSave: true,
        data: Map<String, dynamic>.from(data),
      );
      await prefs.setString(key, _encode(entries));
    });
  }

  /// Records a fallback removal for `(uid, postId)`, superseding any older entry.
  Future<void> recordRemove({required String uid, required String postId}) async {
    final owner = uid.trim();
    if (owner.isEmpty || postId.trim().isEmpty) return;
    await _serialize(owner, () async {
      final prefs = await _safePrefs();
      if (prefs == null) return;
      final key = savedPostsFallbackJournalKey(owner);
      final entries = _decode(prefs.getString(key));
      entries[postId] = const SavedPostsFallbackEntry(isSave: false);
      await prefs.setString(key, _encode(entries));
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
      final prefs = await _safePrefs();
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
  /// is removed so it cannot resurrect or overwrite the applied write. When
  /// [apply] returns `false`, [fallbackEntry] is persisted so reads reflect it
  /// immediately and a later reconcile replays it once the database accepts it.
  ///
  /// Returns `true` when the mutation was either applied to SQLite or durably
  /// persisted in the journal, and `false` only when [SharedPreferences] was
  /// unavailable and [apply] returned `false`.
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
      final prefs = await _safePrefs();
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
      final applied = await apply();
      if (applied) {
        pending.remove(postId);
      } else {
        pending[postId] = fallbackEntry;
      }
      await _persist(prefs, key, pending);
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
      await prefs.remove(key);
      return <String, SavedPostsFallbackEntry>{};
    }
    final pending = Map<String, SavedPostsFallbackEntry>.from(entries);
    try {
      for (final entry in entries.entries) {
        final applied = entry.value.isSave
            ? await onSave(entry.key, entry.value.data ?? const <String, dynamic>{})
            : await onRemove(entry.key);
        if (applied) {
          pending.remove(entry.key);
        }
      }
    } finally {
      await _persist(prefs, key, pending);
    }
    return pending;
  }

  Future<void> _persist(
    SharedPreferences prefs,
    String key,
    Map<String, SavedPostsFallbackEntry> pending,
  ) async {
    if (pending.isEmpty) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, _encode(pending));
    }
  }

  Future<void> _serialize(String owner, Future<void> Function() action) {
    final previous = _inFlight[owner] ?? Future<void>.value();
    final next = previous.catchError((_) {}).then((_) => action());
    final tracked = next.whenComplete(() {
      if (identical(_inFlight[owner], next)) {
        _inFlight.remove(owner);
      }
    });
    _inFlight[owner] = next;
    return tracked;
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
        if (op == 'remove') {
          result[postId] = const SavedPostsFallbackEntry(isSave: false);
        } else if (op == 'save') {
          final rawData = value['data'];
          result[postId] = SavedPostsFallbackEntry(
            isSave: true,
            data: rawData is Map ? Map<String, dynamic>.from(rawData) : const <String, dynamic>{},
          );
        }
      }
      return result;
    } on FormatException {
      return <String, SavedPostsFallbackEntry>{};
    }
  }

  String _encode(Map<String, SavedPostsFallbackEntry> entries) => jsonEncode(
    {
      for (final entry in entries.entries)
        entry.key: entry.value.isSave
            ? <String, dynamic>{'op': 'save', 'data': entry.value.data ?? const <String, dynamic>{}}
            : const <String, dynamic>{'op': 'remove'},
    },
    toEncodable: (value) => value is DateTime ? value.toUtc().toIso8601String() : value.toString(),
  );
}
