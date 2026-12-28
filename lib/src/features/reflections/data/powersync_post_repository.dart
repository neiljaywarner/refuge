import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth;
import 'package:powersync/powersync.dart';

import '../domain/post.dart';
import 'local_post_repository.dart';
import 'post_repository.dart';
import 'reflections_post_repository.dart';

/// PowerSync adapter for Belong reflections.
///
/// Reads merge the Firestore feed with rows in `belong_posts`, so existing
/// posts stay visible. Creates are written to `belong_posts` and also to the
/// Firestore fallback. Care reactions stay on the fallback: this adapter never
/// rewrites another member's post row with client-computed reaction totals.
class PowerSyncPostRepository implements PostRepository, AccountScopedCache {
  PowerSyncPostRepository({
    required this.database,
    required this.fallback,
    String? Function()? currentUid,
  }) : _currentUid = currentUid ?? _firebaseUid;

  final PowerSyncDatabase database;
  final PostRepository fallback;
  final String? Function() _currentUid;

  static String? _firebaseUid() {
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> adoptAccount(String? accountId) => fallback.adoptSignedInAccount(accountId);

  @override
  Future<List<Post>> getPosts({required String spaceKey}) async {
    final remote = await fallback.getPosts(spaceKey: spaceKey);
    return _merge(remote, await _localPosts(spaceKey: spaceKey));
  }

  @override
  Future<Post> createPost(Post post) async {
    final uid = (post.authorId ?? _currentUid() ?? '').trim();
    final authored = uid.isEmpty ? post : post.copyWith(authorId: uid);
    final saved = await fallback.createPost(authored);
    if (uid.isEmpty || saved.id.trim().isEmpty) return saved;
    // Keep the fallback publication status. SQLite durability is not cloud delivery.
    final stored = saved;
    await database.execute(
      'INSERT OR REPLACE INTO belong_posts (id, author_id, space_key, data, created_at) '
      'VALUES (?, ?, ?, ?, ?)',
      [
        stored.id,
        uid,
        canonicalSpaceKey(stored.spaceKey),
        jsonEncode(stored.toJson()),
        stored.timestamp.toUtc().toIso8601String(),
      ],
    );
    return stored;
  }

  @override
  Future<int> deleteByAuthor({required String authorName, String? authorId}) async {
    final uid = authorId?.trim() ?? '';
    if (uid.isNotEmpty) {
      await database.execute('DELETE FROM belong_posts WHERE author_id = ?', [uid]);
    }
    final name = authorName.trim().toLowerCase();
    if (name.isNotEmpty) {
      final rows = await database.getAll('SELECT id, data FROM belong_posts');
      for (final row in rows) {
        final post = _postFromData(row['data']);
        if (post != null && post.authorName.trim().toLowerCase() == name) {
          await database.execute('DELETE FROM belong_posts WHERE id = ?', [row['id']]);
        }
      }
    }
    return fallback.deleteByAuthor(authorName: authorName, authorId: authorId);
  }

  @override
  Future<void> addReaction({required String postId, required String reactionType}) =>
      fallback.addReaction(postId: postId, reactionType: reactionType);

  @override
  Future<void> toggleReaction({
    required String postId,
    required String reactionType,
    required String userId,
    required String displayName,
    String? avatarUrl,
  }) => fallback.toggleReaction(
    postId: postId,
    reactionType: reactionType,
    userId: userId,
    displayName: displayName,
    avatarUrl: avatarUrl,
  );

  @override
  Stream<List<Post>> watchPosts({required String spaceKey}) {
    final controller = StreamController<List<Post>>.broadcast();
    final subscriptions = <StreamSubscription<dynamic>>[];
    var remote = <Post>[];
    var local = <Post>[];

    void emit() {
      if (!controller.isClosed) controller.add(_merge(remote, local));
    }

    controller.onListen = () {
      subscriptions.add(
        fallback.watchPosts(spaceKey: spaceKey).listen((posts) {
          remote = posts;
          emit();
        }),
      );
      subscriptions.add(
        database
            .watch(
              'SELECT data FROM belong_posts WHERE space_key = ?',
              parameters: [canonicalSpaceKey(spaceKey)],
            )
            .listen((rows) {
              local = [for (final row in rows) ?_postFromData(row['data'])];
              emit();
            }),
      );
    };
    controller.onCancel = () async {
      final owned = List<StreamSubscription<dynamic>>.of(subscriptions);
      subscriptions.clear();
      for (final subscription in owned) {
        await subscription.cancel();
      }
    };
    return controller.stream;
  }

  @override
  Future<String?> getQuietDigest({required String spaceKey}) =>
      fallback.getQuietDigest(spaceKey: spaceKey);

  @override
  Future<List<Post>> getPostsByAuthor({required String authorName}) =>
      fallback.getPostsByAuthor(authorName: authorName);

  @override
  Stream<List<Post>> watchPostsByAuthor({required String authorName}) =>
      fallback.watchPostsByAuthor(authorName: authorName);

  @override
  Future<void> toggleSavePost({required String postId}) async {
    final localFallback = fallback;
    if (localFallback is ReflectionsPostRepository) {
      final row = await database.getOptional('SELECT data FROM belong_posts WHERE id = ?', [
        postId,
      ]);
      final local = row == null ? null : _postFromData(row['data']);
      if (local != null) localFallback.absorbLocalSnapshot(local);
    } else if (localFallback is LocalPostRepository) {
      final row = await database.getOptional('SELECT data FROM belong_posts WHERE id = ?', [
        postId,
      ]);
      final local = row == null ? null : _postFromData(row['data']);
      if (local != null) localFallback.absorbCloudPosts([local]);
    }
    await fallback.toggleSavePost(postId: postId);
  }

  @override
  Future<List<Post>> getSavedPosts() => fallback.getSavedPosts();

  @override
  Stream<List<Post>> watchSavedPosts() => fallback.watchSavedPosts();

  Future<List<Post>> _localPosts({required String spaceKey}) async {
    final rows = await database.getAll('SELECT data FROM belong_posts WHERE space_key = ?', [
      canonicalSpaceKey(spaceKey),
    ]);
    return [for (final row in rows) ?_postFromData(row['data'])];
  }

  List<Post> _merge(List<Post> remote, List<Post> local) {
    final byId = <String, Post>{for (final post in remote) post.id: post};
    for (final post in local) {
      // Fallback owns reactions and bookmarks for posts it already has.
      byId.putIfAbsent(post.id, () => post);
    }
    final merged = byId.values.toList()..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return merged;
  }

  Post? _postFromData(Object? raw) {
    if (raw is! String || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return Post.fromJson(Map<String, dynamic>.from(decoded));
    } on FormatException {
      return null;
    }
  }
}
