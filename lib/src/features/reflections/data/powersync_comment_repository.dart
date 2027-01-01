import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth;
import 'package:powersync/powersync.dart';

import '../../../core/logging/app_logger.dart';
import '../../../core/sync/powersync_upload_rejection.dart';
import '../../auth/domain/preprod_demo_account.dart';
import '../domain/comment.dart';
import 'local_comment_repository.dart';
import 'powersync_local_reactions.dart';
import 'powersync_queue_owner.dart';

/// PowerSync adapter for Belong comments and replies.
///
/// Extends [LocalCommentRepository] so the discussion sheet still sees the
/// write-settlement stream. Reads and writes use `belong_comments` only.
class PowerSyncCommentRepository extends LocalCommentRepository {
  PowerSyncCommentRepository({
    required this.database,
    super.isDevMode,
    super.initialComments,
    String? Function()? currentUid,
    Stream<String?>? accountChanges,
  }) : _currentUid = currentUid ?? _firebaseUid {
    _watchAccounts(accountChanges);
    _watchDemoSession();
    _rejectionSub = powerSyncUploadRejectionBus.events.listen((write) {
      if (write.table == 'belong_comments') dropUnsavedComment(write.id);
    });
  }

  /// PowerSync comments never open Firestore. The local thread plus
  /// `belong_comments` is the source of truth while this adapter is selected.
  @override
  FirebaseFirestore? get firestore => null;

  final PowerSyncDatabase database;
  final String? Function() _currentUid;
  final _sessionChanges = StreamController<void>.broadcast();
  StreamSubscription<String?>? _accountSubscription;
  void Function()? _demoListener;
  String? _adoptedUid;
  var _adopted = false;
  var _sessionGeneration = 0;
  final _absorbedIds = <String>{};
  final _absorbedPostIds = <String, String>{};
  StreamSubscription<PowerSyncRejectedWrite>? _rejectionSub;

  static String? _firebaseUid() {
    if (preProdDemoSessionStore.isActive) return kPreProdDemoUserId;
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  void _watchDemoSession() {
    void sync() {
      if (preProdDemoSessionStore.isActive) {
        adoptAccount(kPreProdDemoUserId);
        return;
      }
      // Demo ended. Restore the signed-in member, or the signed-out state.
      adoptAccount(_currentUid());
    }

    _demoListener = sync;
    preProdDemoSessionStore.addListener(sync);
    sync();
  }

  void _watchAccounts(Stream<String?>? accountChanges) {
    var changes = accountChanges;
    if (changes == null) {
      try {
        changes = FirebaseAuth.instance.authStateChanges().map((user) => user?.uid);
      } catch (_) {
        changes = null;
      }
    }
    _accountSubscription = changes?.listen((uid) {
      // A Firebase signed-out event must not replace the demo identity.
      if (preProdDemoSessionStore.isActive) return;
      adoptAccount(uid);
    }, onError: (Object _) {});
  }

  /// Records the signed-in member, or `null` when signed out.
  ///
  /// Cached `belong_comments` rows stay stored but are hidden while signed out.
  void adoptAccount(String? accountId) {
    final normalized = accountId?.trim();
    final next = normalized == null || normalized.isEmpty || normalized == 'guest'
        ? null
        : normalized;
    final changed = !_adopted || next != _adoptedUid;
    _adopted = true;
    _adoptedUid = next;
    if (changed) {
      _sessionGeneration++;
      dropCommentsById(_absorbedIds);
      _absorbedIds.clear();
      _absorbedPostIds.clear();
      if (!_sessionChanges.isClosed) _sessionChanges.add(null);
    }
  }

  @override
  void absorbSyncedComments(Iterable<Comment> comments) {
    if (!_signedIn) return;
    final incoming = comments.toList();
    _absorbedIds.addAll(incoming.map((comment) => comment.id));
    for (final comment in incoming) {
      _absorbedPostIds[comment.id] = comment.postId;
    }
    super.absorbSyncedComments(incoming);
  }

  String get _viewerUid => ((_adopted ? _adoptedUid : _currentUid()) ?? '').trim();

  bool get _signedIn => _viewerUid.isNotEmpty;

  /// Stops following account changes.
  Future<void> disposeSync() async {
    final demoListener = _demoListener;
    if (demoListener != null) preProdDemoSessionStore.removeListener(demoListener);
    _demoListener = null;
    await _rejectionSub?.cancel();
    await _accountSubscription?.cancel();
    await _sessionChanges.close();
  }

  @override
  Future<List<Comment>> getComments({required String postId}) async {
    final generation = _sessionGeneration;
    final local = await _localComments(postId: postId);
    if (generation != _sessionGeneration) {
      final remote = await super.getComments(postId: postId);
      return _merge(remote, const []);
    }
    _dropMissingSynced(local, postId: postId);
    final restored = await _withStoredReactions(local);
    if (generation != _sessionGeneration || !_signedIn) {
      final remote = await super.getComments(postId: postId);
      return _merge(remote, const []);
    }
    absorbSyncedComments(restored);
    final remote = await super.getComments(postId: postId);
    if (generation != _sessionGeneration || !_signedIn) return _merge(remote, const []);
    return _merge(remote, local);
  }

  @override
  Future<Comment> addComment(Comment comment) async {
    // Capture the author before the awaited write so an account switch cannot reassign it.
    final uid = _viewerUid;
    final saved = await super.addComment(comment);
    if (uid.isEmpty || saved.id.trim().isEmpty) {
      dropUnsavedComment(saved.id);
      throw StateError('Comment was not stored in belong_comments');
    }
    var queued = false;
    var writeFailed = false;
    try {
      queued = await enqueueIfQueueOwnedBy(
        database,
        uid,
        'INSERT OR REPLACE INTO belong_comments '
        '(id, author_id, post_id, parent_comment_id, data, created_at) '
        'VALUES (?, ?, ?, ?, ?, ?)',
        [
          saved.id,
          uid,
          saved.postId,
          saved.parentCommentId,
          jsonEncode(saved.toJson()),
          saved.timestamp.toUtc().toIso8601String(),
        ],
      );
    } catch (error, stack) {
      writeFailed = true;
      AppLogger.warning('PowerSync comment write failed', error, stack);
    }
    if (!queued) {
      dropUnsavedComment(saved.id);
      // A queue owned by another account, or a failed SQLite write, did not
      // store the comment. The caller must not report it as sent.
      throw StateError('Comment was not stored in belong_comments');
    }
    if (writeFailed) throw StateError('Comment was not stored in belong_comments');
    return saved;
  }

  @override
  Stream<List<Comment>> watchComments({required String postId}) {
    final controller = StreamController<List<Comment>>.broadcast();
    final subscriptions = <StreamSubscription<dynamic>>[];
    var remote = <Comment>[];
    var local = <Comment>[];

    void emit() {
      if (!controller.isClosed) {
        controller.add(_merge(remote, _signedIn ? local : const []));
      }
    }

    controller.onListen = () {
      subscriptions.add(
        super.watchComments(postId: postId).listen((comments) {
          remote = comments;
          emit();
        }),
      );
      subscriptions.add(
        database
            .watch('SELECT data FROM belong_comments WHERE post_id = ?', parameters: [postId])
            .listen((rows) async {
              final generation = _sessionGeneration;
              local = [for (final row in rows) ?_commentFromData(row['data'])];
              _dropMissingSynced(local, postId: postId);
              final restored = await _withStoredReactions(local);
              if (generation != _sessionGeneration || !_signedIn) {
                local = [];
                emit();
                return;
              }
              absorbSyncedComments(restored);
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
  Future<int> getCommentCount({required String postId}) async =>
      (await getComments(postId: postId)).length;

  @override
  Stream<int> watchCommentCount({required String postId}) =>
      watchComments(postId: postId).map((comments) => comments.length);

  Future<List<Comment>> _localComments({required String postId}) async {
    if (!_signedIn) return const [];
    try {
      final rows = await database.getAll('SELECT data FROM belong_comments WHERE post_id = ?', [
        postId,
      ]);
      return [for (final row in rows) ?_commentFromData(row['data'])];
    } on Object {
      return const [];
    }
  }

  void _dropMissingSynced(List<Comment> local, {required String postId}) {
    final present = {for (final comment in local) comment.id};
    final missing = {
      for (final id in _absorbedIds)
        if (!present.contains(id) && _absorbedPostIds[id] == postId) id,
    };
    if (missing.isEmpty) return;
    dropCommentsById(missing);
    _absorbedIds.removeAll(missing);
    _absorbedPostIds.removeWhere((id, _) => missing.contains(id));
  }

  List<Comment> _merge(List<Comment> remote, List<Comment> local) {
    final byId = <String, Comment>{for (final comment in remote) comment.id: comment};
    for (final comment in local) {
      // Fallback owns reaction updates for comments it already has.
      byId.putIfAbsent(comment.id, () => comment);
    }
    return byId.values.toList()..sort((a, b) => a.timestamp.compareTo(b.timestamp));
  }

  Comment? _commentFromData(Object? raw) {
    if (raw is! String || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return Comment.fromJson(Map<String, dynamic>.from(decoded));
    } on Object {
      return null;
    }
  }

  @override
  Future<void> toggleReaction({
    required String commentId,
    required String reactionType,
    required String userId,
    required String displayName,
    String? avatarUrl,
  }) async {
    await super.toggleReaction(
      commentId: commentId,
      reactionType: reactionType,
      userId: userId,
      displayName: displayName,
      avatarUrl: avatarUrl,
    );
    final comment = cachedComment(commentId);
    final uid = _viewerUid;
    if (comment == null || uid.isEmpty) return;
    await saveLocalReactions(
      database: database,
      table: localCommentReactionsTable,
      userId: uid,
      targetId: commentId,
      reactions: comment.reactions,
      reactionMembers: comment.reactionMembers,
    );
  }

  Future<List<Comment>> _withStoredReactions(List<Comment> comments) async {
    final uid = _viewerUid;
    if (uid.isEmpty) return comments;
    final restored = <Comment>[];
    for (final comment in comments) {
      final existing = cachedComment(comment.id);
      if (existing != null && existing.reactions.isNotEmpty) {
        restored.add(
          comment.copyWith(
            reactions: existing.reactions,
            reactionMembers: existing.reactionMembers,
          ),
        );
        continue;
      }
      final stored = await readLocalReactions(
        database: database,
        table: localCommentReactionsTable,
        userId: uid,
        targetId: comment.id,
      );
      restored.add(
        stored == null
            ? comment
            : comment.copyWith(
                reactions: stored.reactions,
                reactionMembers: stored.reactionMembers,
              ),
      );
    }
    return restored;
  }

  @override
  Future<int> deleteByAuthor({required String authorName, String? authorId}) async {
    final uid = authorId?.trim() ?? '';
    final viewer = _viewerUid;
    if (uid.isNotEmpty && viewer.isNotEmpty && viewer == uid) {
      // Self-erase removes local SQLite rows only when this member still owns the
      // shared queue. Queuing a local DELETE is not server confirmation (uploads
      // may be offline or rejected with HTTP 403), so fail closed below.
      await enqueueIfQueueOwnedBy(
        database,
        uid,
        'DELETE FROM belong_comments WHERE author_id = ?',
        [uid],
      );
    }
    await super.deleteByAuthor(authorName: authorName, authorId: authorId);
    // Neither a moderator client (refused by the owner-scoped gateway) nor an
    // offline/queued self-erase can confirm server-side PowerSync deletion.
    // Keep Circle Ban pending until a privileged server-side erase confirms it.
    throw const PowerSyncEraseUnconfirmedException('comments');
  }
}
