import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/post.dart';
import '../domain/saved_posts_repository.dart';
import 'firestore_saved_posts_repository.dart';
import 'local_account_scope.dart';
import 'saved_posts_providers.dart';

/// Legacy device-global keys. They are intentionally unread so a second
/// account cannot inherit the first account's private bookmarks.
const savedPostIdsPrefsKey = 'belong_saved_post_ids_v1';
const savedPostsCachePrefsKey = 'belong_saved_posts_cache_v1';

/// Scoped bookmark id list. [scope] comes from [localAccountScope].
String savedPostIdsKeyForScope(String scope) => 'belong_saved_post_ids_v1_$scope';

/// Scoped bookmark snapshots. [scope] comes from [localAccountScope].
String savedPostsCacheKeyForScope(String scope) => 'belong_saved_posts_cache_v1_$scope';

/// Persists private "Save for Later" bookmarks locally in [SharedPreferences]
/// and mirrors them through [SavedPostsRepository] to the signed-in member's
/// private store (`users/{uid}/saved_posts/{postId}` on the Firestore default).
///
/// Local keys include the Firebase uid and the dev/prod partition. Sign-out
/// and account switches call [adoptAccount], which points later reads and
/// writes at the new member's bucket.
class SavedPostsStore {
  SavedPostsStore({
    this.customFirestore,
    this.customUserId,
    this.environment = 'dev',
    this.savedPostsRepository,
  });

  final FirebaseFirestore? customFirestore;
  final String? customUserId;
  final String environment;
  final SavedPostsRepository? savedPostsRepository;
  String? _accountId;
  bool _adopted = false;
  SavedPostsRepository? _resolvedRepository;

  /// Guards [SharedPreferences.getInstance] inside a dedicated zone so widget
  /// tests that do not register a `shared_preferences` mock channel never leak
  /// an unhandled `Completer.completeError` into `FakeAsync`.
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

  SavedPostsRepository get _repository =>
      savedPostsRepository ??
      (_resolvedRepository ??= customFirestore != null
          ? FirestoreSavedPostsRepository(customFirestore: customFirestore)
          : resolveSavedPostsRepository(environment: environment));

  /// Points later local reads and writes at [accountId].
  ///
  /// Null is the signed-out bucket. Calling this does not copy another
  /// account's bookmarks forward.
  void adoptAccount(String? accountId) {
    _adopted = true;
    final trimmed = accountId?.trim();
    _accountId = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  String get _scope => localAccountScope(environment: environment, accountId: _uid);

  String? get _uid {
    if (_adopted) return _accountId;
    final explicit = customUserId?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    try {
      if (Firebase.apps.isNotEmpty) {
        return FirebaseAuth.instance.currentUser?.uid;
      }
    } catch (_) {}
    return null;
  }

  /// Reads saved post IDs from local [SharedPreferences] and, when signed in,
  /// merges any IDs stored in `users/{uid}/saved_posts`.
  Future<Set<String>> readSavedIds() async {
    final ids = <String>{};
    try {
      final prefs = await _safePrefs();
      final stored = prefs?.getStringList(savedPostIdsKeyForScope(_scope));
      if (stored != null) {
        ids.addAll(stored.where((id) => id.trim().isNotEmpty));
      }
    } catch (_) {}

    final uid = _uid;
    if (uid != null) {
      try {
        ids.addAll(await _repository.readSavedIds(uid));
      } catch (_) {}
    }
    return ids;
  }

  /// Reads full cached [Post] snapshots so bookmarked cloud posts remain
  /// available offline and across restarts before their origin space is opened.
  Future<Map<String, Post>> readSavedPostSnapshots() async {
    final result = <String, Post>{};
    try {
      final prefs = await _safePrefs();
      final rawJson = prefs?.getString(savedPostsCacheKeyForScope(_scope));
      if (rawJson != null && rawJson.isNotEmpty) {
        final decoded = jsonDecode(rawJson);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            final value = entry.value;
            if (value is Map) {
              final post = Post.fromJson(Map<String, dynamic>.from(value)).copyWith(isSaved: true);
              if (post.id.isNotEmpty) {
                result[post.id] = post;
              }
            }
          }
        }
      }
    } catch (_) {}

    final uid = _uid;
    if (uid != null) {
      try {
        for (final snapshot in await _repository.readSavedSnapshots(uid)) {
          final data = snapshot.data;
          final post = Post.fromJson({...data, 'id': data['id'] ?? snapshot.postId})
              .copyWith(isSaved: true);
          if (post.id.isNotEmpty) {
            result[post.id] = post;
          }
        }
      } catch (_) {}
    }
    return result;
  }

  /// Persists the updated set of saved post IDs and snapshots locally, and
  /// mirrors the specific [postId] toggle through the selected repository.
  Future<void> persistToggle({
    required String postId,
    required bool isSaved,
    required Set<String> allSavedIds,
    required Iterable<Post> savedPosts,
    Post? toggledPost,
  }) async {
    // Bind writes to the account that started this mutation. AuthGate can
    // adopt another account while SharedPreferences or the saved-posts
    // repository is awaiting.
    final scope = _scope;
    final uid = _uid;
    try {
      final prefs = await _safePrefs();
      if (prefs != null) {
        await prefs.setStringList(savedPostIdsKeyForScope(scope), allSavedIds.toList());
        final cacheMap = <String, Map<String, dynamic>>{
          for (final post in savedPosts)
            if (allSavedIds.contains(post.id)) post.id: post.copyWith(isSaved: true).toJson(),
        };
        if (isSaved && toggledPost != null) {
          cacheMap[postId] = toggledPost.copyWith(isSaved: true).toJson();
        } else if (!isSaved) {
          cacheMap.remove(postId);
        }
        await prefs.setString(savedPostsCacheKeyForScope(scope), jsonEncode(cacheMap));
      }
    } catch (_) {}

    if (uid == null) return;
    try {
      if (isSaved) {
        await _repository.save(
          uid: uid,
          postId: postId,
          data: {
            if (toggledPost != null) ...toggledPost.copyWith(isSaved: true).toJson(),
            'id': postId,
            'savedAt': DateTime.now().toUtc().toIso8601String(),
          },
        );
      } else {
        await _repository.remove(uid: uid, postId: postId);
      }
    } catch (_) {}
  }

  /// Writes [post] into [accountId]'s bookmark bucket without adopting that account.
  ///
  /// Used when a delete rollback must restore the originating member's saved
  /// row after [adoptAccount] has already pointed this store at someone else.
  Future<void> persistSavedPostForAccount({required String? accountId, required Post post}) async {
    final scope = localAccountScope(environment: environment, accountId: accountId);
    try {
      final prefs = await _safePrefs();
      if (prefs != null) {
        final ids = {...?prefs.getStringList(savedPostIdsKeyForScope(scope)), post.id};
        await prefs.setStringList(savedPostIdsKeyForScope(scope), ids.toList());
        final cache = <String, dynamic>{};
        final raw = prefs.getString(savedPostsCacheKeyForScope(scope));
        if (raw != null && raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            cache.addAll(Map<String, dynamic>.from(decoded));
          }
        }
        cache[post.id] = post.copyWith(isSaved: true).toJson();
        await prefs.setString(savedPostsCacheKeyForScope(scope), jsonEncode(cache));
      }
    } catch (_) {}

    final uid = accountId?.trim();
    if (uid == null || uid.isEmpty || uid == 'guest') return;
    try {
      await _repository.save(
        uid: uid,
        postId: post.id,
        data: {
          ...post.copyWith(isSaved: true).toJson(),
          'id': post.id,
          'savedAt': DateTime.now().toUtc().toIso8601String(),
        },
      );
    } catch (_) {}
  }
}
