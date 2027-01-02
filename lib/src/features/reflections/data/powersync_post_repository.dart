import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth;
import 'package:powersync/powersync.dart';

import '../../../core/logging/app_logger.dart';
import '../../../core/sync/powersync_upload_rejection.dart';
import '../../auth/domain/preprod_demo_account.dart';
import '../domain/post.dart';
import 'local_account_scope.dart';
import 'local_post_repository.dart';
import 'pending_post_outbox.dart';
import 'post_repository.dart';
import 'powersync_local_reactions.dart';
import 'powersync_queue_owner.dart';
import 'reflections_post_repository.dart';

/// PowerSync adapter for Belong reflections.
///
/// Reads merge the local fallback with rows in `belong_posts`. Creates are
/// written to `belong_posts`. Care reactions are stored in a local-only table
/// so they survive reload. This adapter never rewrites another member's post.
class PowerSyncPostRepository implements PostRepository, AccountScopedCache {
  PowerSyncPostRepository({
    required this.database,
    required this.fallback,
    String? Function()? currentUid,
    this.existingPostLookup,
  }) : _currentUid = currentUid ?? _firebaseUid {
    _rejectionSub = powerSyncUploadRejectionBus.events.listen(_onRejectedWrite);
  }

  final PowerSyncDatabase database;
  final PostRepository fallback;
  final String? Function() _currentUid;

  /// Optional `belong_posts` existence check used while replaying the outbox.
  ///
  /// Production leaves this null and queries [database]. Tests inject a
  /// wrapper that pauses so a sign-out can land while the lookup is in flight.
  final Future<bool> Function(String postId)? existingPostLookup;

  /// Session set by [adoptAccount]. Until the auth gate adopts an account, the
  /// signed-in Firebase user decides whether cached rows are readable.
  String? _adoptedUid;
  var _adopted = false;
  var _sessionGeneration = 0;
  final _sessionChanges = StreamController<void>.broadcast();
  final _absorbedIds = <String>{};
  final _rejectedPostIds = <String>{};
  StreamSubscription<PowerSyncRejectedWrite>? _rejectionSub;
  Future<void>? _outboxReplay;
  var _outboxReplayGeneration = 0;

  /// Stops listening for gateway refusals.
  Future<void> disposeRejections() async => _rejectionSub?.cancel();

  void _onRejectedWrite(PowerSyncRejectedWrite write) {
    if (write.table != 'belong_posts') return;
    _rejectedPostIds.add(write.id);
    final localFallback = fallback;
    if (localFallback is LocalPostRepository) localFallback.dropPostsById({write.id});
    _absorbedIds.remove(write.id);
    if (!_sessionChanges.isClosed) _sessionChanges.add(null);
  }

  List<Post> _visibleLocal(Iterable<Post> posts) => [
    for (final post in posts)
      if (!_rejectedPostIds.contains(post.id)) post,
  ];

  static String? _firebaseUid() {
    if (preProdDemoSessionStore.isActive) return kPreProdDemoUserId;
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  String get _viewerUid => ((_adopted ? _adoptedUid : _currentUid()) ?? '').trim();

  /// Cached `belong_posts` rows are only readable while a member is signed in.
  bool get _signedIn => _viewerUid.isNotEmpty;

  @override
  Future<void> adoptAccount(String? accountId) async {
    final normalized = accountId?.trim();
    final next = normalized == null || normalized.isEmpty || normalized == 'guest'
        ? null
        : normalized;
    final changed = !_adopted || next != _adoptedUid;
    _adopted = true;
    _adoptedUid = next;
    // Keep the previous member's queued writes; only hide them while signed out.
    if (changed) {
      _sessionGeneration++;
      final localFallback = fallback;
      if (localFallback is LocalPostRepository) localFallback.dropPostsById(_absorbedIds);
      _absorbedIds.clear();
      _rejectedPostIds.clear();
      if (!_sessionChanges.isClosed) _sessionChanges.add(null);
    }
    await fallback.adoptSignedInAccount(accountId);
    await _replayPendingOutbox();
  }

  @override
  Future<List<Post>> getPosts({required String spaceKey}) async {
    await _replayPendingOutbox();
    final generation = _sessionGeneration;
    final local = await _localPosts(spaceKey: spaceKey);
    _dropMissingSynced(local, spaceKey: spaceKey);
    await _absorb(local);
    final remote = await fallback.getPosts(spaceKey: spaceKey);
    if (generation != _sessionGeneration || !_signedIn) return _merge(remote, const []);
    return _merge(remote, local);
  }

  @override
  Future<Post> createPost(Post post) => _createPost(post);

  Future<Post> _createPost(Post post, {bool Function()? isCurrent}) async {
    final uid = (post.authorId ?? _viewerUid).trim();
    final authored = uid.isEmpty ? post : post.copyWith(authorId: uid);
    final saved = await fallback.createPost(authored);
    if (uid.isEmpty || saved.id.trim().isEmpty) {
      final localFallback = fallback;
      if (localFallback is LocalPostRepository) localFallback.dropPostsById({saved.id});
      return saved.copyWith(publishStatus: .failed);
    }
    // A failed fallback result was not saved anywhere; never queue it for upload.
    if (saved.publishStatus == PostPublishStatus.failed) return saved;
    if (isCurrent != null && !isCurrent()) {
      final localFallback = fallback;
      if (localFallback is LocalPostRepository) localFallback.dropPostsById({saved.id});
      return saved.copyWith(publishStatus: .failed);
    }
    _rejectedPostIds.remove(saved.id);
    // Local durability is the PowerSync row. Mark confirmed so the composer
    // does not report a failed publish after the SQLite write.
    final stored = saved.copyWith(publishStatus: .confirmed);
    var queued = false;
    try {
      queued = await enqueueIfQueueOwnedBy(
        database,
        uid,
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
    } catch (error, stack) {
      AppLogger.warning('PowerSync post write failed', error, stack);
    }
    // The in-memory fallback is not durable. A reload reads `belong_posts`.
    if (!queued) {
      final localFallback = fallback;
      if (localFallback is LocalPostRepository) localFallback.dropPostsById({stored.id});
      return stored.copyWith(publishStatus: .failed);
    }
    if (isCurrent != null && !isCurrent()) {
      final localFallback = fallback;
      if (localFallback is LocalPostRepository) localFallback.dropPostsById({stored.id});
    }
    return stored;
  }

  @override
  Future<int> deleteByAuthor({required String authorName, String? authorId}) async {
    final uid = authorId?.trim() ?? '';
    final viewer = _viewerUid;
    if (uid.isNotEmpty && viewer.isNotEmpty && viewer == uid) {
      // Self-erase removes local SQLite rows only when this member still owns the
      // shared queue. Queuing a local DELETE is not server confirmation (uploads
      // may be offline or rejected with HTTP 403), so fail closed below.
      await enqueueIfQueueOwnedBy(database, uid, 'DELETE FROM belong_posts WHERE author_id = ?', [
        uid,
      ]);
    }
    await fallback.deleteByAuthor(authorName: authorName, authorId: authorId);
    // Neither a moderator client (refused by the owner-scoped gateway) nor an
    // offline/queued self-erase can confirm server-side PowerSync deletion.
    // Keep Circle Ban pending until a privileged server-side erase confirms it.
    throw const PowerSyncEraseUnconfirmedException('posts');
  }

  @override
  Future<void> addReaction({required String postId, required String reactionType}) async {
    await _ensurePost(postId);
    await fallback.addReaction(postId: postId, reactionType: reactionType);
  }

  @override
  Future<void> toggleReaction({
    required String postId,
    required String reactionType,
    required String userId,
    required String displayName,
    String? avatarUrl,
  }) async {
    await _ensurePost(postId);
    await fallback.toggleReaction(
      postId: postId,
      reactionType: reactionType,
      userId: userId,
      displayName: displayName,
      avatarUrl: avatarUrl,
    );
    final localFallback = fallback;
    final post = localFallback is LocalPostRepository ? localFallback.cachedPost(postId) : null;
    final uid = _viewerUid;
    if (post == null || uid.isEmpty) return;
    await saveLocalReactions(
      database: database,
      table: localPostReactionsTable,
      userId: uid,
      targetId: postId,
      reactions: post.reactions,
      reactionMembers: post.reactionMembers,
    );
  }

  @override
  Stream<List<Post>> watchPosts({required String spaceKey}) {
    final controller = StreamController<List<Post>>.broadcast();
    final subscriptions = <StreamSubscription<dynamic>>[];
    var remote = <Post>[];
    var local = <Post>[];

    void emit() {
      if (!controller.isClosed) {
        controller.add(_merge(remote, _signedIn ? _visibleLocal(local) : const []));
      }
    }

    controller.onListen = () {
      unawaited(_replayPendingOutbox());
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
            .listen((rows) async {
              final generation = _sessionGeneration;
              local = _visibleLocal([for (final row in rows) ?_postFromData(row['data'])]);
              _dropMissingSynced(local, spaceKey: spaceKey);
              await _absorb(local);
              if (generation != _sessionGeneration || !_signedIn) local = [];
              emit();
            }),
      );
      subscriptions.add(_sessionChanges.stream.listen((_) => emit()));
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
  Future<List<Post>> getPostsByAuthor({required String authorName}) async {
    final generation = _sessionGeneration;
    await _absorb(_visibleLocal(await _allLocalPosts()));
    if (generation != _sessionGeneration || !_signedIn) return const [];
    return fallback.getPostsByAuthor(authorName: authorName);
  }

  @override
  Stream<List<Post>> watchPostsByAuthor({required String authorName}) {
    final controller = StreamController<List<Post>>.broadcast();
    final subscriptions = <StreamSubscription<dynamic>>[];
    controller.onListen = () {
      subscriptions.add(
        database.watch('SELECT data FROM belong_posts').listen((rows) {
          unawaited(_absorb(_visibleLocal([for (final row in rows) ?_postFromData(row['data'])])));
        }),
      );
      subscriptions.add(fallback.watchPostsByAuthor(authorName: authorName).listen(controller.add));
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
  Future<void> toggleSavePost({required String postId}) async {
    final generation = _sessionGeneration;
    if (_signedIn) {
      final localFallback = fallback;
      if (localFallback is ReflectionsPostRepository || localFallback is LocalPostRepository) {
        final row = await database.getOptional('SELECT data FROM belong_posts WHERE id = ?', [
          postId,
        ]);
        if (generation != _sessionGeneration || !_signedIn) return;
        final local = row == null ? null : _postFromData(row['data']);
        if (local != null && !_rejectedPostIds.contains(local.id)) {
          if (localFallback is ReflectionsPostRepository) {
            localFallback.absorbLocalSnapshot(local);
          } else if (localFallback is LocalPostRepository) {
            localFallback.absorbPrivateSnapshot(local);
          }
        }
      }
    }
    if (generation != _sessionGeneration) return;
    await fallback.toggleSavePost(postId: postId);
  }

  @override
  Future<List<Post>> getSavedPosts() => fallback.getSavedPosts();

  @override
  Stream<List<Post>> watchSavedPosts() => fallback.watchSavedPosts();

  Future<void> _absorb(Iterable<Post> posts) async {
    if (!_signedIn) return;
    final generation = _sessionGeneration;
    final localFallback = fallback;
    if (localFallback is! LocalPostRepository) return;
    final uid = _viewerUid;
    final incoming = <Post>[];
    for (final post in posts) {
      final existing = localFallback.cachedPost(post.id);
      // A synced row must not rewind a reaction already held for this session.
      if (existing != null) {
        incoming.add(
          post.copyWith(
            reactions: existing.reactions,
            reactionMembers: existing.reactionMembers,
            isSaved: existing.isSaved || post.isSaved,
          ),
        );
        continue;
      }
      final stored = await readLocalReactions(
        database: database,
        table: localPostReactionsTable,
        userId: uid,
        targetId: post.id,
      );
      incoming.add(
        stored == null
            ? post
            : post.copyWith(
                reactions: stored.reactions,
                reactionMembers: stored.reactionMembers,
                isSaved: post.isSaved,
              ),
      );
    }
    // An account change during the reaction reads must not restore the previous cache.
    if (generation != _sessionGeneration || !_signedIn || _viewerUid != uid) return;
    _absorbedIds.addAll(incoming.map((post) => post.id));
    localFallback.absorbCloudPosts(incoming);
  }

  void _dropMissingSynced(List<Post> local, {required String spaceKey}) {
    final present = {for (final post in local) post.id};
    final space = canonicalSpaceKey(spaceKey);
    final localFallback = fallback;
    final missing = <String>{};
    for (final id in _absorbedIds) {
      if (present.contains(id)) continue;
      final cached = localFallback is LocalPostRepository ? localFallback.cachedPost(id) : null;
      if (cached == null || canonicalSpaceKey(cached.spaceKey) != space) continue;
      missing.add(id);
    }
    if (missing.isEmpty) return;
    if (localFallback is LocalPostRepository) localFallback.dropPostsById(missing);
    _absorbedIds.removeAll(missing);
  }

  Future<void> _ensurePost(String postId) async {
    if (!_signedIn) return;
    // Capture the session before the read. _absorb records the session only
    // after this read returns, so an account change during the read could
    // otherwise restore the previous member's post into the new cache.
    final generation = _sessionGeneration;
    final uid = _viewerUid;
    try {
      final row = await database.getOptional('SELECT data FROM belong_posts WHERE id = ?', [
        postId,
      ]);
      if (generation != _sessionGeneration || !_signedIn || _viewerUid != uid) return;
      final post = row == null ? null : _postFromData(row['data']);
      if (post != null) await _absorb([post]);
    } on Object {
      return;
    }
  }

  Future<List<Post>> _allLocalPosts() async {
    final generation = _sessionGeneration;
    if (!_signedIn) return const [];
    try {
      final rows = await database.getAll('SELECT data FROM belong_posts');
      if (generation != _sessionGeneration || !_signedIn) return const [];
      return _visibleLocal([for (final row in rows) ?_postFromData(row['data'])]);
    } on Object {
      return const [];
    }
  }

  Future<List<Post>> _localPosts({required String spaceKey}) async {
    final generation = _sessionGeneration;
    if (!_signedIn) return const [];
    try {
      final rows = await database.getAll('SELECT data FROM belong_posts WHERE space_key = ?', [
        canonicalSpaceKey(spaceKey),
      ]);
      if (generation != _sessionGeneration || !_signedIn) return const [];
      return _visibleLocal([for (final row in rows) ?_postFromData(row['data'])]);
    } on Object {
      return const [];
    }
  }

  /// Copies Firestore-era pending reflections into PowerSync after this
  /// adapter replaces [ReflectionsPostRepository] as the feed store.
  Future<void> _replayPendingOutbox() async {
    while (_outboxReplay != null) {
      final inFlight = _outboxReplay!;
      final generation = _outboxReplayGeneration;
      await inFlight;
      if (generation == _sessionGeneration || !_signedIn) return;
    }
    final replay = _replayPendingOutboxBody();
    _outboxReplay = replay;
    _outboxReplayGeneration = _sessionGeneration;
    try {
      await replay;
    } finally {
      if (identical(_outboxReplay, replay)) _outboxReplay = null;
    }
  }

  Future<void> _replayPendingOutboxBody() async {
    if (!_signedIn) return;
    final generation = _sessionGeneration;
    final uid = _viewerUid;
    final localFallback = fallback;
    final isDevMode = localFallback is LocalPostRepository ? localFallback.isDevMode : true;
    final outbox = PendingPostOutbox(
      environment: reflectionEnvironment(isDevMode: isDevMode),
      accountId: uid,
    );
    final pending = await outbox.readAll();
    if (pending.isEmpty) return;
    if (generation != _sessionGeneration || !_signedIn || _viewerUid != uid) return;
    for (final post in pending) {
      if (generation != _sessionGeneration || !_signedIn || _viewerUid != uid) return;
      try {
        final lookup = existingPostLookup;
        final exists = lookup != null
            ? await lookup(post.id)
            : (await database.getOptional('SELECT id FROM belong_posts WHERE id = ?', [post.id])) !=
                  null;
        if (exists) {
          // A sign-out during the lookup must not drop the durable outbox item.
          if (generation != _sessionGeneration || !_signedIn || _viewerUid != uid) {
            return;
          }
          await outbox.remove(post.id);
          continue;
        }
      } on Object {
        // A failed lookup must not drop the durable outbox item.
      }
      // The member may have signed out or switched while the lookup ran.
      // Keep the durable entry for the original account's next session.
      if (generation != _sessionGeneration || !_signedIn || _viewerUid != uid) return;
      final authored = (post.authorId ?? '').trim().isEmpty ? post.copyWith(authorId: uid) : post;
      final saved = await _createPost(
        authored,
        isCurrent: () => generation == _sessionGeneration && _signedIn && _viewerUid == uid,
      );
      // Recheck after createPost. A session change during the write must keep
      // the outbox item and must not leave the draft in the fallback.
      if (generation != _sessionGeneration || !_signedIn || _viewerUid != uid) {
        if (localFallback is LocalPostRepository) {
          localFallback.dropPostsById({saved.id, post.id});
        }
        return;
      }
      if (saved.publishStatus != PostPublishStatus.failed) {
        await outbox.remove(post.id);
      }
    }
  }

  List<Post> _merge(List<Post> remote, List<Post> local) {
    final byId = <String, Post>{
      for (final post in remote)
        if (!_rejectedPostIds.contains(post.id)) post.id: post,
    };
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
    } on Object {
      return null;
    }
  }
}
