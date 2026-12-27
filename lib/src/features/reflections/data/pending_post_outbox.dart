import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/post.dart';
import 'local_account_scope.dart';

/// Durable queue of reflections that are not yet confirmed by a cloud store.
///
/// Keys include the Firebase uid and the dev/prod partition so a second
/// account on the same device cannot read the first account's drafts.
class PendingPostOutbox {
  PendingPostOutbox({this.environment = 'dev', String? accountId, this.memory, this.preferences})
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
      'belong_pending_posts_v1_${localAccountScope(environment: environment, accountId: _normalize(accountId))}';

  String get storageKey => storageKeyFor(_accountId);

  Future<bool> enqueue(Post post, {String? storageKey}) {
    final key = storageKey ?? this.storageKey;
    return _serialized(() => _enqueue(post, key));
  }

  Future<bool> _enqueue(Post post, String key) async {
    final current = await _tryReadAll(key);
    if (current == null) return false;
    final next = [
      for (final existing in current)
        if (existing.id != post.id) existing,
      post,
    ];
    return _write(next, key);
  }

  /// Pending rows, or an empty list when storage is unavailable.
  ///
  /// Callers that must not treat a failed read as an empty queue should use
  /// [readAllIfAvailable] and abort when it returns null.
  Future<List<Post>> readAll({String? storageKey}) async =>
      await readAllIfAvailable(storageKey: storageKey) ?? const [];

  /// Pending rows, or `null` when the durable store could not be read.
  Future<List<Post>?> readAllIfAvailable({String? storageKey}) {
    final key = storageKey ?? this.storageKey;
    return _serialized(() => _tryReadAll(key));
  }

  /// Reads [key]. Returns `null` when storage is unavailable so a later write
  /// cannot replace a durable queue with an empty list.
  Future<List<Post>?> _tryReadAll(String key) async {
    final raw = await _readRaw(key);
    if (!raw.available) return null;
    final value = raw.value;
    if (value == null || value.isEmpty) return const [];
    try {
      final decoded = jsonDecode(value);
      if (decoded is! List) return const [];
      final posts = <Post>[];
      for (final item in decoded) {
        if (item is Map) {
          final post = Post.fromJson(Map<String, dynamic>.from(item));
          if (post.id.isNotEmpty) posts.add(post);
        }
      }
      return posts;
    } catch (_) {
      return const [];
    }
  }

  Future<Set<String>> ids({String? storageKey}) async {
    final posts = await readAll(storageKey: storageKey);
    return {for (final post in posts) post.id};
  }

  Future<bool> remove(String id, {String? storageKey}) {
    final key = storageKey ?? this.storageKey;
    return _serialized(() => _remove(id, key));
  }

  Future<bool> _remove(String id, String key) async {
    final current = await _tryReadAll(key);
    if (current == null) return false;
    return _write([
      for (final post in current)
        if (post.id != id) post,
    ], key);
  }

  Future<bool> removeWhere(bool Function(Post post) test, {String? storageKey}) {
    final key = storageKey ?? this.storageKey;
    return _serialized(() => _removeWhere(test, key));
  }

  Future<bool> _removeWhere(bool Function(Post post) test, String key) async {
    final current = await _tryReadAll(key);
    if (current == null) return false;
    return _write([
      for (final post in current)
        if (!test(post)) post,
    ], key);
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

  Future<_RawOutboxRead> _readRaw(String key) async {
    final stored = memory;
    if (stored != null) return _RawOutboxRead.ok(stored[key]);
    final prefs = await _safePrefs();
    if (prefs == null) return const _RawOutboxRead.unavailable();
    try {
      return _RawOutboxRead.ok(prefs.getString(key));
    } catch (_) {
      return const _RawOutboxRead.unavailable();
    }
  }

  Future<bool> _write(List<Post> posts, String key) async {
    final encoded = jsonEncode([for (final post in posts) post.toJson()]);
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

class _RawOutboxRead {
  const _RawOutboxRead.ok(this.value) : available = true;
  const _RawOutboxRead.unavailable() : value = null, available = false;

  final String? value;
  final bool available;
}
