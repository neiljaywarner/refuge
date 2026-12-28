import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth;
import 'package:powersync/powersync.dart';

import '../domain/comment.dart';
import 'local_comment_repository.dart';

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
  }) : _currentUid = currentUid ?? _firebaseUid;

  final PowerSyncDatabase database;
  final String? Function() _currentUid;

  static String? _firebaseUid() {
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<Comment>> getComments({required String postId}) async {
    final remote = await super.getComments(postId: postId);
    return _merge(remote, await _localComments(postId: postId));
  }

  @override
  Future<Comment> addComment(Comment comment) async {
    final uid = (_currentUid() ?? '').trim();
    final saved = await super.addComment(comment);
    if (uid.isEmpty || saved.id.trim().isEmpty) return saved;
    await database.execute(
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
    return saved;
  }

  @override
  Stream<List<Comment>> watchComments({required String postId}) {
    final controller = StreamController<List<Comment>>.broadcast();
    final subscriptions = <StreamSubscription<dynamic>>[];
    var remote = <Comment>[];
    var local = <Comment>[];

    void emit() {
      if (!controller.isClosed) controller.add(_merge(remote, local));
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
    };
    controller.onCancel = () async {
      for (final subscription in subscriptions) {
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
    if (uid.isNotEmpty) {
      await database.execute('DELETE FROM belong_comments WHERE author_id = ?', [uid]);
    }
    final name = authorName.trim().toLowerCase();
    if (name.isNotEmpty) {
      final rows = await database.getAll('SELECT id, data FROM belong_comments');
      for (final row in rows) {
        final comment = _commentFromData(row['data']);
        if (comment != null && comment.authorName.trim().toLowerCase() == name) {
          await database.execute('DELETE FROM belong_comments WHERE id = ?', [row['id']]);
        }
      }
    }
    return super.deleteByAuthor(authorName: authorName, authorId: authorId);
  }
}
