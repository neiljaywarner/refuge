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
  final DateTime? recordedAt,
});

/// Durable per-member replay journal for Saved Posts mutations made while
/// PowerSync fell back to Firestore without a bound SQLite database (#1212).
///
/// Reconciling these entries before reading or writing SQLite ensures a
/// bookmark removed during fallback cannot return when SQLite is bound again.
class SavedPostsFallbackJournal {
  SavedPostsFallbackJournal({
    @visibleForTesting this.prefsProvider,
    @visibleForTesting DateTime Function()? clock,
    @visibleForTesting this.assumeNativeCrossTabLock,
  }) : _clock = clock ?? DateTime.now;

  static final String _instanceId = Random().nextInt(1 << 30).toRadixString(36);
  static const _maxLocklessMergeAttempts = 3;
  int _revisionCounter = 0;

  @visibleForTesting
  final Future<SharedPreferences?> Function()? prefsProvider;

  @visibleForTesting
  final bool? assumeNativeCrossTabLock;

  final DateTime Function() _clock;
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
    await _serialize(owner, (nativeLockHeld) async {
      final prefs = await _loadFreshPrefs();
      if (prefs == null) {
        throw StateError(
          'SharedPreferences is unavailable; could not record fallback save for $postId.',
        );
      }
      final key = savedPostsFallbackJournalKey(owner);
      final entry = SavedPostsFallbackEntry(
        isSave: true,
        data: Map<String, dynamic>.from(data),
        revision: _nextRevision(),
        recordedAt: _clock().toUtc(),
      );
      await _mergeAndPersistUpsert(prefs, key, postId, entry, nativeLockHeld: nativeLockHeld);
    });
  }

  /// Records a fallback removal for `(uid, postId)`, superseding any older entry.
  Future<void> recordRemove({required String uid, required String postId}) async {
    final owner = uid.trim();
    if (owner.isEmpty || postId.trim().isEmpty) return;
    await _serialize(owner, (nativeLockHeld) async {
      final prefs = await _loadFreshPrefs();
      if (prefs == null) {
        throw StateError(
          'SharedPreferences is unavailable; could not record fallback removal for $postId.',
        );
      }
      final key = savedPostsFallbackJournalKey(owner);
      final entry = SavedPostsFallbackEntry(
        isSave: false,
        revision: _nextRevision(),
        recordedAt: _clock().toUtc(),
      );
      await _mergeAndPersistUpsert(prefs, key, postId, entry, nativeLockHeld: nativeLockHeld);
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
    required Future<bool> Function(String postId, DateTime? recordedAt) onRemove,
  }) async {
    final owner = uid.trim();
    if (owner.isEmpty) return const {};
    var remaining = const <String, SavedPostsFallbackEntry>{};
    await _serialize(owner, (nativeLockHeld) async {
      final prefs = await _loadFreshPrefs();
      if (prefs == null) return;
      final key = savedPostsFallbackJournalKey(owner);
      final pending = await _reconcileLoaded(
        prefs: prefs,
        key: key,
        onSave: onSave,
        onRemove: onRemove,
        nativeLockHeld: nativeLockHeld,
      );
      remaining = Map<String, SavedPostsFallbackEntry>.unmodifiable(pending);
    });
    return remaining;
  }

  /// Reconciles pending fallback entries for [uid], then runs [apply] for
  /// [postId] inside the same per-member serialization chain.
  ///
  /// Rejects with [StateError] before calling [apply] when [SharedPreferences]
  /// is unavailable so an older opposite entry in durable preferences cannot
  /// survive and later reverse a mutation that was reported as succeeded.
  ///
  /// When [apply] returns `true`, any stale pending entry for `(uid, postId)`
  /// that has not been superseded by another tab is removed so it cannot
  /// resurrect or overwrite the applied write. When [apply] returns `false`,
  /// [fallbackEntry] is merged into the latest on-disk journal and persisted
  /// so reads reflect it immediately and a later reconcile replays it once the
  /// database accepts it.
  ///
  /// Throws [StateError] when [SharedPreferences] is unavailable or when
  /// persisting to [SharedPreferences] fails (`setString` or `remove` returns
  /// `false`).
  Future<bool> applyMutation({
    required String uid,
    required String postId,
    required SavedPostsFallbackEntry fallbackEntry,
    required Future<bool> Function(String postId, Map<String, dynamic> data) onReconcileSave,
    required Future<bool> Function(String postId, DateTime? recordedAt) onReconcileRemove,
    required Future<bool> Function() apply,
  }) async {
    final owner = uid.trim();
    if (owner.isEmpty || postId.trim().isEmpty) return true;
    await _serialize(owner, (nativeLockHeld) async {
      final prefs = await _loadFreshPrefs();
      if (prefs == null) {
        throw StateError(
          'SharedPreferences is unavailable; could not safely reconcile or apply bookmark mutation '
          'for $postId.',
        );
      }
      final key = savedPostsFallbackJournalKey(owner);
      final pending = await _reconcileLoaded(
        prefs: prefs,
        key: key,
        onSave: onReconcileSave,
        onRemove: onReconcileRemove,
        nativeLockHeld: nativeLockHeld,
      );
      final baselineForPost = pending[postId];
      final applied = await apply();
      if (applied) {
        if (baselineForPost != null) {
          await _mergeAndPersistApplied(prefs, key, {
            postId: baselineForPost,
          }, nativeLockHeld: nativeLockHeld);
        }
      } else {
        final entry = SavedPostsFallbackEntry(
          isSave: fallbackEntry.isSave,
          data: fallbackEntry.data == null ? null : Map<String, dynamic>.from(fallbackEntry.data!),
          revision: _nextRevision(),
          recordedAt: fallbackEntry.recordedAt?.toUtc() ?? _clock().toUtc(),
        );
        await _mergeAndPersistUpsert(prefs, key, postId, entry, nativeLockHeld: nativeLockHeld);
      }
    });
    return true;
  }

  Future<Map<String, SavedPostsFallbackEntry>> _reconcileLoaded({
    required SharedPreferences prefs,
    required String key,
    required Future<bool> Function(String postId, Map<String, dynamic> data) onSave,
    required Future<bool> Function(String postId, DateTime? recordedAt) onRemove,
    required bool nativeLockHeld,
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
            : await onRemove(entry.key, entry.value.recordedAt);
        if (applied) {
          appliedEntries[entry.key] = entry.value;
        }
      }
    } finally {
      if (appliedEntries.isNotEmpty) {
        await _mergeAndPersistApplied(prefs, key, appliedEntries, nativeLockHeld: nativeLockHeld);
      }
    }
    if (appliedEntries.isEmpty) {
      await prefs.reload();
    }
    return _decode(prefs.getString(key));
  }

  Future<void> _mergeAndPersistUpsert(
    SharedPreferences prefs,
    String key,
    String postId,
    SavedPostsFallbackEntry entry, {
    required bool nativeLockHeld,
  }) async {
    final effectiveLockHeld = assumeNativeCrossTabLock ?? nativeLockHeld;
    final maxAttempts = effectiveLockHeld ? 1 : _maxLocklessMergeAttempts;
    SavedPostsFallbackEntry? previousForPost;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      await prefs.reload();
      final latest = _decode(prefs.getString(key));
      if (attempt == 0) {
        previousForPost = latest[postId];
      }
      latest[postId] = entry;
      await _writeEntries(prefs, key, latest);
      if (effectiveLockHeld) return;
      await prefs.reload();
      final verified = _decode(prefs.getString(key));
      final persisted = verified[postId];
      if (_entriesMatch(persisted, entry)) return;
      if (persisted != null &&
          (previousForPost == null || !_entriesMatch(persisted, previousForPost))) {
        // Another tab wrote a genuinely newer revision for the same postId.
        return;
      }
    }
  }

  Future<void> _mergeAndPersistApplied(
    SharedPreferences prefs,
    String key,
    Map<String, SavedPostsFallbackEntry> appliedEntries, {
    required bool nativeLockHeld,
  }) async {
    final effectiveLockHeld = assumeNativeCrossTabLock ?? nativeLockHeld;
    final maxAttempts = effectiveLockHeld ? 1 : _maxLocklessMergeAttempts;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      await prefs.reload();
      final latest = _decode(prefs.getString(key));
      var changed = false;
      for (final applied in appliedEntries.entries) {
        if (latest.containsKey(applied.key) && _entriesMatch(latest[applied.key], applied.value)) {
          latest.remove(applied.key);
          changed = true;
        }
      }
      if (!changed) return;
      await _writeEntries(prefs, key, latest);
      if (effectiveLockHeld) return;
      await prefs.reload();
      final verified = _decode(prefs.getString(key));
      final stillPresent = appliedEntries.entries.any(
        (applied) =>
            verified.containsKey(applied.key) &&
            _entriesMatch(verified[applied.key], applied.value),
      );
      if (!stillPresent) return;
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

  Future<void> _serialize(String owner, Future<void> Function(bool nativeLockHeld) action) {
    final previous = _inFlight[owner] ?? Future<void>.value();
    final lockName = 'belong_saved_posts_journal_${Uri.encodeComponent(owner)}';
    final next = previous
        .catchError((_) {})
        .then(
          (_) => withCrossTabJournalLock(
            lockName,
            ({required nativeLockHeld}) => action(nativeLockHeld),
          ),
        );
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
        final rawAt = value['at'];
        final recordedAt = rawAt is String ? DateTime.tryParse(rawAt)?.toUtc() : null;
        if (op == 'remove') {
          result[postId] = SavedPostsFallbackEntry(
            isSave: false,
            revision: revision,
            recordedAt: recordedAt,
          );
        } else if (op == 'save') {
          final rawData = value['data'];
          result[postId] = SavedPostsFallbackEntry(
            isSave: true,
            data: rawData is Map ? Map<String, dynamic>.from(rawData) : const <String, dynamic>{},
            revision: revision,
            recordedAt: recordedAt,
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
        if (entry.value.recordedAt != null) 'at': entry.value.recordedAt!.toUtc().toIso8601String(),
      },
  });
}
