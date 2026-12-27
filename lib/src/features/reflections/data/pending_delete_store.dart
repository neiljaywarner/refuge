import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'local_account_scope.dart';

/// Durable ids of reflections whose cloud delete has not settled yet.
///
/// Keys include the Firebase uid and the dev/prod partition so a second
/// account on the same device cannot inherit the first account's deletes.
class PendingDeleteStore {
  PendingDeleteStore({this.environment = 'dev', String? accountId, this.memory, this.preferences})
    : _accountId = _normalize(accountId);

  final String environment;
  String? _accountId;
  Future<void> _tail = Future<void>.value();

  /// When set, tests skip [SharedPreferences].
  final Map<String, String>? memory;

  /// Optional preferences loader. Tests use this to simulate an unavailable store.
  final Future<SharedPreferences?> Function()? preferences;

  String? get accountId => _accountId;

  void adoptAccount(String? accountId) {
    _accountId = _normalize(accountId);
  }

  String storageKeyFor(String? accountId) =>
      'belong_pending_deletes_v1_${localAccountScope(environment: environment, accountId: _normalize(accountId))}';

  String get storageKey => storageKeyFor(_accountId);

  Future<bool> add(String postId, {String? storageKey}) {
    final key = storageKey ?? this.storageKey;
    return _serialized(() => _add(postId, key));
  }

  Future<bool> remove(String postId, {String? storageKey}) {
    final key = storageKey ?? this.storageKey;
    return _serialized(() => _remove(postId, key));
  }

  /// Deleted ids, or `null` when the durable store could not be read.
  Future<Set<String>?> idsIfAvailable({String? storageKey}) {
    final key = storageKey ?? this.storageKey;
    return _serialized(() => _tryRead(key));
  }

  Future<Set<String>> ids({String? storageKey}) async =>
      await idsIfAvailable(storageKey: storageKey) ?? const {};

  Future<bool> _add(String postId, String key) async {
    final current = await _tryRead(key);
    if (current == null) return false;
    return _write({...current, postId}, key);
  }

  Future<bool> _remove(String postId, String key) async {
    final current = await _tryRead(key);
    if (current == null) return false;
    return _write({
      for (final id in current)
        if (id != postId) id,
    }, key);
  }

  Future<Set<String>?> _tryRead(String key) async {
    final raw = await _readRaw(key);
    if (!raw.available) return null;
    final value = raw.value;
    if (value == null || value.isEmpty) return <String>{};
    try {
      final decoded = jsonDecode(value);
      if (decoded is! List) return <String>{};
      return {
        for (final item in decoded)
          if (item is String && item.trim().isNotEmpty) item.trim(),
      };
    } catch (_) {
      return <String>{};
    }
  }

  Future<_RawDeleteRead> _readRaw(String key) async {
    final stored = memory;
    if (stored != null) return _RawDeleteRead.ok(stored[key]);
    final prefs = await _safePrefs();
    if (prefs == null) return const _RawDeleteRead.unavailable();
    try {
      return _RawDeleteRead.ok(prefs.getString(key));
    } catch (_) {
      return const _RawDeleteRead.unavailable();
    }
  }

  Future<bool> _write(Set<String> ids, String key) async {
    final encoded = jsonEncode(ids.toList()..sort());
    final stored = memory;
    if (stored != null) {
      stored[key] = encoded;
      return true;
    }
    final prefs = await _safePrefs();
    if (prefs == null) return false;
    try {
      final written = await prefs.setString(key, encoded);
      if (!written) await _reloadAfterFailedWrite(prefs);
      return written;
    } catch (_) {
      await _reloadAfterFailedWrite(prefs);
      return false;
    }
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final result = Completer<T>();
    _tail = _tail.then((_) async {
      try {
        result.complete(await action());
      } catch (error, stack) {
        result.completeError(error, stack);
      }
    });
    return result.future;
  }

  Future<void> _reloadAfterFailedWrite(SharedPreferences prefs) async {
    try {
      await prefs.reload();
    } catch (_) {}
  }

  Future<SharedPreferences?> _safePrefs() {
    final loader = preferences;
    if (loader != null) return loader();
    final result = Completer<SharedPreferences?>();
    runZonedGuarded(
      () async {
        try {
          final prefs = await SharedPreferences.getInstance().timeout(
            const Duration(milliseconds: 300),
          );
          if (!result.isCompleted) result.complete(prefs);
        } catch (_) {
          if (!result.isCompleted) result.complete(null);
        }
      },
      (Object error, StackTrace stack) {
        if (!result.isCompleted) result.complete(null);
      },
    );
    return result.future.timeout(const Duration(milliseconds: 400), onTimeout: () => null);
  }

  static String? _normalize(String? accountId) {
    final trimmed = accountId?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed;
  }
}

class _RawDeleteRead {
  const _RawDeleteRead.ok(this.value) : available = true;
  const _RawDeleteRead.unavailable() : value = null, available = false;

  final String? value;
  final bool available;
}
