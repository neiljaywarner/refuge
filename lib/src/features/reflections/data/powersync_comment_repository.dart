import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth;
import 'package:powersync/powersync.dart';

import '../../../core/logging/app_logger.dart';
import '../domain/comment.dart';
import 'local_comment_repository.dart';
import 'powersync_queue_owner.dart';

/// PowerSync adapter for Belong comments and replies.
///
/// Extends [LocalCommentRepository] so the discussion sheet still sees the
/// Firestore write-settlement stream. Reads merge that Firestore thread with
/// rows in `belong_comments`. New comments are written to both.
class PowerSyncCommentRepository extends LocalCommentRepository {
  PowerSyncCommentRepository({
    required this.database,
    super.isDevMode,
    super.initialComments,
    String? Function()? currentUid,
    Stream<String?>? accountChanges,
  }) : _currentUid = currentUid ?? _firebaseUid {
    _watchAccounts(accountChanges);
  }

  final PowerSyncDatabase database;
  final String? Function() _currentUid;
  final _sessionChanges = StreamController<void>.broadcast();
  StreamSubscription<String?>? _accountSubscription;
  String? _adoptedUid;
  var _adopted = false;

  static String? _firebaseUid() {
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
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
    _accountSubscription = changes?.listen(adoptAccount, onError: (Object _) {});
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
    if (changed && !_sessionChanges.isClosed) {
      _sessionChanges.add(null);
    }
  }

  String get _viewerUid => ((_adopted ? _adoptedUid : _currentUid()) ?? '').trim();

  bool get _signedIn => _viewerUid.isNotEmpty;

  /// Stops following account changes.
  Future<void> disposeSync() async {
    await _accountSubscription?.cancel();
    await _sessionChanges.close();
  }

  @override
  Future<List<Comment>> getComments({required String postId}) async {
    final remote = await super.getComments(postId: postId);
    return _merge(remote, await _localComments(postId: postId));
  }

  @override
  Future<Comment> addComment(Comment comment) async {
    // Capture the author before the awaited write so an account switch cannot reassign it.
    final uid = (_currentUid() ?? '').trim();
    final saved = await super.addComment(comment);
    if (uid.isEmpty || saved.id.trim().isEmpty) return saved;
    try {
      await enqueueIfQueueOwnedBy(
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
      // The superclass already published the comment. Returning it keeps the
      // sheet from reporting "not saved" and retrying under a new id.
      AppLogger.warning('PowerSync comment mirror failed for an accepted comment', error, stack);
    }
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
            .listen((rows) {
              local = [for (final row in rows) ?_commentFromData(row['data'])];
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
    final rows = await database.getAll('SELECT data FROM belong_comments WHERE post_id = ?', [
      postId,
    ]);
    return [for (final row in rows) ?_commentFromData(row['data'])];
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
    } on FormatException {
      return null;
    }
  }

  @override
  Future<int> deleteByAuthor({required String authorName, String? authorId}) async {
    final uid = authorId?.trim() ?? '';
    final viewer = _viewerUid;
    if (uid.isEmpty || viewer.isEmpty || viewer != uid) {
      // Display names are not unique, and the owner-scoped gateway refuses a
      // moderator's DELETE of another member's rows. Leave shared rows alone and
      // report the PowerSync erase as unconfirmed so Circle Ban keeps it pending.
      await super.deleteByAuthor(authorName: authorName, authorId: authorId);
      throw const PowerSyncEraseUnconfirmedException('comments');
    }
    // The viewer is this repository's account, not the shared queue owner. Another
    // tab can claim the queue, so check sync_owner inside the DELETE transaction.
    final owned = await enqueueIfQueueOwnedBy(
      database,
      uid,
      'DELETE FROM belong_comments WHERE author_id = ?',
      [uid],
    );
    if (!owned) {
      await super.deleteByAuthor(authorName: authorName, authorId: authorId);
      throw const PowerSyncEraseUnconfirmedException('comments');
    }
    return super.deleteByAuthor(authorName: authorName, authorId: authorId);
  }
}
