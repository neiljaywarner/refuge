import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth;

import '../../auth/domain/preprod_demo_account.dart';

import 'package:firebase_core/firebase_core.dart';

import '../../../core/logging/app_logger.dart';
import '../../admin/data/authored_document_erase.dart';
import '../domain/comment.dart';
import '../domain/reaction_member.dart';
import 'comment_repository.dart';

/// Final result of a Firestore comment write that outlived the client timeout.
///
/// The discussion sheet listens so a late rejection can restore the reply
/// and a late success can clear the pending notice (#981).
class CommentWriteSettlement {
  const CommentWriteSettlement({required this.commentId, this.error});

  final String commentId;
  final Object? error;

  bool get succeeded => error == null;
}

/// In-memory, broadcast stream implementation of [CommentRepository] with
/// Firebase Cloud Firestore dual-redundancy and dev-mode isolation.
///
/// In production (`AppFlavor.prod`), starts with an empty store so only real
/// community discussions appear. Hardcoded sample threads are gated to dev mode.
///
/// When Firestore is available, [getComments] and [watchComments] also read
/// other members' comments from the `comments` (prod) or `comments_dev` (dev)
/// collection and merge them into the local store by id (#662).
class LocalCommentRepository implements CommentRepository {
  static final LocalCommentRepository instance = LocalCommentRepository();

  final List<Comment> _store = [];
  final StreamController<List<Comment>> _controller = StreamController<List<Comment>>.broadcast();
  final StreamController<CommentWriteSettlement> _writeSettlements =
      StreamController<CommentWriteSettlement>.broadcast();
  final FirebaseFirestore? customFirestore;

  /// Whether this repository uses dev seed data and the `comments_dev` collection.
  final bool isDevMode;

  /// Optional override for the signed-in member's uid (used by tests).
  final String? Function()? currentUid;

  /// How long to wait for a Firestore write acknowledgement before treating
  /// the send as still in flight. The underlying `set` is not cancelled.
  final Duration firestoreTimeout;

  /// Success or rejection of a write that already timed out on the client.
  Stream<CommentWriteSettlement> get commentWriteSettlements => _writeSettlements.stream;

  /// Firestore collection for comments. Dev builds never touch prod threads.
  String get collectionName => isDevMode ? 'comments_dev' : 'comments';

  static const Duration defaultFirestoreTimeout = Duration(seconds: 2);

  String? get _authorUid {
    if (preProdDemoSessionStore.isActive) return kPreProdDemoUserId;
    final override = currentUid;
    if (override != null) return override();
    try {
      if (Firebase.apps.isEmpty) return null;
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  FirebaseFirestore? get firestore {
    // A pre-prod demo session has no Firebase user. Keep comments local.
    if (preProdDemoSessionStore.isActive) return null;
    if (customFirestore != null) return customFirestore;
    try {
      if (Firebase.apps.isNotEmpty) {
        return FirebaseFirestore.instance;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  LocalCommentRepository({
    List<Comment>? initialComments,
    this.isDevMode = true,
    this.customFirestore,
    this.currentUid,
    this.firestoreTimeout = defaultFirestoreTimeout,
  }) {
    if (initialComments != null) {
      _store.addAll(initialComments);
    } else if (isDevMode) {
      _seedInitialData();
    }
  }

  void _seedInitialData() {
    final now = DateTime.now();

    _store.addAll([
      // Thread under Post 1 (David M. prayer request)
      Comment(
        id: 'c1_1',
        postId: '1',
        authorName: 'Pastor Thomas (Melbourne)',
        content: 'Praying for you David. Hebrews 4:10 reminds us that resting is entering His rest. Be gentle with your routine.',
        toneTag: '[Prayer]',
        timestamp: now.subtract(const Duration(minutes: 25)),
        reactions: {'pray': 4, 'peace': 3},
      ),
      Comment(
        id: 'c1_1_reply',
        postId: '1',
        parentCommentId: 'c1_1',
        authorName: 'David M. (UK)',
        content: 'Thank you Pastor Thomas, that verse brings a lot of reassurance today. Grateful for this quiet community.',
        toneTag: '[Comfort Only]',
        timestamp: now.subtract(const Duration(minutes: 15)),
        reactions: {'peace': 2},
      ),
      Comment(
        id: 'c1_2',
        postId: '1',
        authorName: 'Elena R. (Colorado)',
        content: 'Transitioning routines is so disorienting for autistic brains. Sending quiet prayers and holding space for you.',
        toneTag: '[Support]',
        timestamp: now.subtract(const Duration(minutes: 20)),
        reactions: {'pray': 2, 'peace': 4},
      ),

      // Thread under Post 4 (Nathan K. Church Acoustics Meme)
      Comment(
        id: 'c4_1',
        postId: '4',
        authorName: 'Caleb T. (Fort Worth)',
        content: 'The reverberation decay calculation is too real! Loop earplugs completely changed worship service for me.',
        toneTag: '[Relatable]',
        timestamp: now.subtract(const Duration(minutes: 10)),
        reactions: {'relatable': 6},
      ),
      Comment(
        id: 'c4_1_reply',
        postId: '4',
        parentCommentId: 'c4_1',
        authorName: 'Nathan K. (Texas)',
        content: 'Right?! Especially during the high-hat cymbal on the drum kit. Essential gear!',
        toneTag: '[Relatable]',
        timestamp: now.subtract(const Duration(minutes: 6)),
        reactions: {'relatable': 3},
      ),

      // Thread under Post 6 (Belong Organizer Welcome)
      Comment(
        id: 'c6_1',
        postId: '6',
        authorName: 'Hannah W. (Dallas)',
        content: 'So happy to be here. My special interest is sensory gardening and native Texas wildflowers!',
        toneTag: '[Welcome]',
        timestamp: now.subtract(const Duration(minutes: 7)),
        reactions: {'encouraged': 5},
      ),
    ]);
  }

  @override
  Future<List<Comment>> getComments({required String postId}) async {
    final fs = firestore;
    if (fs != null) {
      try {
        final snap = await _threadQuery(fs, postId).get().timeout(firestoreTimeout);
        _mergeRemote(snap.docs.map((doc) => commentFromFirestore(doc.id, doc.data())));
      } catch (_) {
        // Offline, timed out, or denied: show the local thread only.
      }
    }
    return _getOrderedThread(postId);
  }

  Query<Map<String, dynamic>> _threadQuery(FirebaseFirestore fs, String postId) =>
      fs.collection(collectionName).where('postId', isEqualTo: postId);

  /// Copies synced comments into the in-memory thread so reactions can find them.
  void absorbSyncedComments(Iterable<Comment> comments) => _mergeRemote(comments);

  /// Comment currently held in the in-memory thread, if any.
  Comment? cachedComment(String id) {
    final index = _store.indexWhere((comment) => comment.id == id);
    return index == -1 ? null : _store[index];
  }

  /// Removes synced comments copied into this thread so sign-out hides them.
  void dropCommentsById(Set<String> ids) {
    if (ids.isEmpty) return;
    final before = _store.length;
    _store.removeWhere((comment) => ids.contains(comment.id));
    if (_store.length != before && !_controller.isClosed) {
      _controller.add(List.unmodifiable(_store));
    }
  }

  /// Merges remote comments into [_store] by id and notifies listeners when
  /// anything changed. Remote copies replace local ones so other members'
  /// reactions show up.
  void _mergeRemote(Iterable<Comment?> remote) {
    var changed = false;
    for (final comment in remote) {
      if (comment == null) continue;
      final index = _store.indexWhere((c) => c.id == comment.id);
      if (index == -1) {
        _store.add(comment);
        changed = true;
      } else if (!_sameComment(_store[index], comment)) {
        final local = _store[index];
        final members = retainKnownReactors(
          counts: comment.reactions,
          incoming: comment.reactionMembers,
          known: local.reactionMembers,
        );
        _store[index] = identical(members, comment.reactionMembers)
            ? comment
            : comment.copyWith(reactionMembers: members);
        changed = true;
      }
    }
    if (changed && !_controller.isClosed) {
      _controller.add(List.unmodifiable(_store));
    }
  }

  static bool _sameComment(Comment a, Comment b) {
    if (a != b) return false;
    if (a.reactions.length != b.reactions.length) return false;
    for (final entry in a.reactions.entries) {
      if (b.reactions[entry.key] != entry.value) return false;
    }
    return true;
  }

  @override
  Future<Comment> addComment(Comment comment) async {
    final fs = firestore;
    final authorId = _authorUid;
    // Published rules require createsAsSelf(): authorId == request.auth.uid.
    // A missing uid would be denied, so fail visibly instead of writing a
    // document that cannot pass (#978).
    if (fs != null && (authorId == null || authorId.isEmpty)) {
      throw StateError('Comment was not saved: the signed-in member id is missing.');
    }

    _store.add(comment);
    _controller.add(List.unmodifiable(_store));

    if (fs != null) {
      late final Future<void> write;
      try {
        write = persistCommentToFirestore(fs, comment, authorId);
        await write.timeout(firestoreTimeout);
      } on TimeoutException {
        // The client bound expired, but set() is still running. Keep the
        // optimistic comment and tell the sheet how the write actually ends.
        // Roll back only if Firestore later returns a definite error (#978).
        unawaited(
          write.then<void>(
            (_) {
              _emitWriteSettlement(CommentWriteSettlement(commentId: comment.id));
            },
            onError: (Object error, StackTrace stack) {
              // Any late error means the write did not land, so roll back and
              // report it, not only FirebaseException (#981).
              _removeLocalComment(comment.id);
              _emitWriteSettlement(CommentWriteSettlement(commentId: comment.id, error: error));
              talker.handle(error, stack, 'Firestore comment write failed after timeout');
            },
          ),
        );
        rethrow;
      } catch (error, stack) {
        _removeLocalComment(comment.id);
        talker.handle(error, stack, 'Firestore comment write failed');
        rethrow;
      }
    }

    return comment;
  }

  /// The Firestore write, without the local timeout. Tests may override this
  /// to hang or fail without mocking sealed Firestore types.
  Future<void> persistCommentToFirestore(FirebaseFirestore fs, Comment comment, String? authorId) =>
      fs
          .collection(collectionName)
          .doc(comment.id)
          .set(firestoreCommentData(comment, authorId: authorId));

  void _emitWriteSettlement(CommentWriteSettlement settlement) {
    if (_writeSettlements.isClosed) return;
    _writeSettlements.add(settlement);
  }

  /// Drops a comment that never reached durable storage.
  void dropUnsavedComment(String id) => _removeLocalComment(id);

  void _removeLocalComment(String id) {
    _store.removeWhere((c) => c.id == id);
    if (!_controller.isClosed) {
      _controller.add(List.unmodifiable(_store));
    }
  }

  @override
  Future<int> deleteByAuthor({required String authorName, String? authorId}) async {
    final name = authorName.trim().toLowerCase();
    final uid = authorId?.trim() ?? '';
    if (name.isEmpty && uid.isEmpty) return 0;
    final before = _store.length;
    final removedIds = _store
        .where((comment) => comment.authorName.trim().toLowerCase() == name)
        .map((comment) => comment.id)
        .toList();
    _store.removeWhere((comment) => comment.authorName.trim().toLowerCase() == name);
    final removed = before - _store.length;
    if (removed > 0) {
      _controller.add(List.unmodifiable(_store));
    }
    final fs = firestore;
    if (fs != null) {
      try {
        await deleteAuthoredDocuments(
          collection: fs.collection(collectionName),
          authorName: authorName,
          authorId: authorId,
        );
        for (final id in removedIds) {
          await fs.collection(collectionName).doc(id).delete();
        }
      } catch (error, stack) {
        talker.handle(error, stack, 'Firestore comment ban erase failed');
        rethrow;
      }
    }
    return removed;
  }

  @override
  Future<void> addReaction({required String commentId, required String reactionType}) =>
      toggleReaction(
        commentId: commentId,
        reactionType: reactionType,
        userId: 'current_user',
        displayName: 'Fellowship Member',
      );

  @override
  Future<void> toggleReaction({
    required String commentId,
    required String reactionType,
    required String userId,
    required String displayName,
    String? avatarUrl,
  }) async {
    final index = _store.indexWhere((c) => c.id == commentId);
    if (index != -1) {
      final existing = _store[index];
      final currentMembers = List<ReactionMember>.from(
        existing.reactionMembers[reactionType] ?? const [],
      );
      final existingIndex = currentMembers.indexWhere((m) => m.userId == userId);

      final updatedReactionMembers = Map<String, List<ReactionMember>>.from(
        existing.reactionMembers,
      );
      final updatedReactions = Map<String, int>.from(existing.reactions);
      int incrementAmount = 1;

      if (existingIndex != -1) {
        // Toggle OFF
        currentMembers.removeAt(existingIndex);
        final currentCount = updatedReactions[reactionType] ?? 1;
        updatedReactions[reactionType] = currentCount > 0 ? currentCount - 1 : 0;
        incrementAmount = -1;
      } else {
        // Toggle ON
        currentMembers.add(
          ReactionMember(
            userId: userId,
            displayName: displayName,
            avatarUrl: avatarUrl,
            timestamp: DateTime.now(),
          ),
        );
        final currentCount = updatedReactions[reactionType] ?? 0;
        updatedReactions[reactionType] = currentCount + 1;
        incrementAmount = 1;
      }

      updatedReactionMembers[reactionType] = currentMembers;
      _store[index] = existing.copyWith(
        reactions: updatedReactions,
        reactionMembers: updatedReactionMembers,
      );
      _controller.add(List.unmodifiable(_store));

      final fs = firestore;
      if (fs != null) {
        try {
          await fs
              .collection(collectionName)
              .doc(commentId)
              .update({'reactions.$reactionType': FieldValue.increment(incrementAmount)})
              .timeout(firestoreTimeout);
        } catch (_) {
          // Silent edge fallback
        }
      }
    }
  }

  @override
  Stream<List<Comment>> watchComments({required String postId}) {
    StreamSubscription<List<Comment>>? localSub;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? remoteSub;
    late final StreamController<List<Comment>> out;
    out = StreamController<List<Comment>>(
      onListen: () {
        out.add(_getOrderedThread(postId));
        localSub = _controller.stream.listen((_) {
          if (!out.isClosed) out.add(_getOrderedThread(postId));
        });
        final fs = firestore;
        if (fs != null) {
          try {
            remoteSub = _threadQuery(fs, postId).snapshots().listen(
              (snap) =>
                  _mergeRemote(snap.docs.map((doc) => commentFromFirestore(doc.id, doc.data()))),
              onError: (Object _) {
                // Offline or denied: keep the local thread.
              },
            );
          } catch (_) {
            // Firestore unavailable: keep the local thread.
          }
        }
      },
      onCancel: () async {
        await localSub?.cancel();
        await remoteSub?.cancel();
      },
    );
    return out.stream;
  }

  @override
  Future<int> getCommentCount({required String postId}) async =>
      _store.where((c) => c.postId == postId).length;

  @override
  Stream<int> watchCommentCount({required String postId}) =>
      watchComments(postId: postId).map((comments) => comments.length);

  @override
  Future<List<Comment>> getCommentsByAuthor({required String authorName}) async =>
      _store.where((c) => _matchesAuthor(c.authorName, authorName)).toList();

  @override
  Stream<List<Comment>> watchCommentsByAuthor({required String authorName}) {
    Stream<List<Comment>> generator() async* {
      yield _store.where((c) => _matchesAuthor(c.authorName, authorName)).toList();
      yield* _controller.stream.map(
        (comments) => comments.where((c) => _matchesAuthor(c.authorName, authorName)).toList(),
      );
    }

    return generator().asBroadcastStream();
  }

  static bool _matchesAuthor(String commentAuthor, String targetAuthor) {
    final a = commentAuthor.trim().toLowerCase();
    final b = targetAuthor.trim().toLowerCase();
    if (a == b) return true;
    final aFirst = a.split(RegExp(r'[\s(]')).first;
    final bFirst = b.split(RegExp(r'[\s(]')).first;
    if (aFirst.isNotEmpty && bFirst.isNotEmpty && aFirst == bFirst) return true;
    return a.contains(b) || b.contains(a);
  }

  /// Returns comments ordered hierarchically: top-level comments first,
  /// immediately followed by their child replies.
  List<Comment> _getOrderedThread(String postId) {
    final postComments = _store.where((c) => c.postId == postId).toList();
    final topLevel = postComments.where((c) => !c.isNested).toList()
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    final result = <Comment>[];
    for (final parent in topLevel) {
      result.add(parent);
      final children = postComments.where((c) => c.parentCommentId == parent.id).toList()
        ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
      result.addAll(children);
    }

    // Include any orphaned nested comments gracefully
    final orphaned = postComments.where(
      (c) => c.isNested && !result.any((item) => item.id == c.id),
    );
    result.addAll(orphaned);

    return result;
  }

  @override
  Future<Map<String, DateTime>> getLatestActivityTimestamps() async {
    final map = <String, DateTime>{};
    for (final c in _store) {
      final existing = map[c.postId];
      if (existing == null || c.timestamp.isAfter(existing)) {
        map[c.postId] = c.timestamp;
      }
    }
    return map;
  }

  @override
  Future<Map<String, int>> getAllCommentCounts() async {
    final map = <String, int>{};
    for (final c in _store) {
      map[c.postId] = (map[c.postId] ?? 0) + 1;
    }
    return map;
  }
}

/// Firestore document body for [comment]. [authorId] is the Firebase uid of
/// the member who wrote it, so security rules can limit edits and deletes to
/// the author (#662).
Map<String, dynamic> firestoreCommentData(Comment comment, {String? authorId}) => {
  'postId': comment.postId,
  if (comment.parentCommentId != null) 'parentCommentId': comment.parentCommentId,
  'authorName': comment.authorName,
  if (authorId != null && authorId.isNotEmpty) 'authorId': authorId,
  'content': comment.content,
  'toneTag': comment.toneTag,
  'timestamp': comment.timestamp.toIso8601String(),
  'reactions': comment.reactions,
};

/// Parses a Firestore comment document. Returns `null` when the document has
/// no `postId` or `content`, so malformed rows never reach the thread.
Comment? commentFromFirestore(String id, Map<String, dynamic> data) {
  final postId = data['postId'];
  final content = data['content'];
  if (postId is! String || postId.isEmpty || content is! String) return null;

  final rawTimestamp = data['timestamp'];
  final DateTime timestamp = switch (rawTimestamp) {
    Timestamp ts => ts.toDate(),
    String s => DateTime.tryParse(s) ?? DateTime.fromMillisecondsSinceEpoch(0),
    int ms => DateTime.fromMillisecondsSinceEpoch(ms),
    _ => DateTime.fromMillisecondsSinceEpoch(0),
  };

  final reactions = <String, int>{};
  final stored = data['reactions'];
  if (stored is Map) {
    for (final entry in stored.entries) {
      final count = entry.value;
      if (count is num) reactions[entry.key.toString()] = count.toInt();
    }
  }

  final parent = data['parentCommentId'];
  return Comment(
    id: id,
    postId: postId,
    parentCommentId: parent is String && parent.isNotEmpty ? parent : null,
    authorName: data['authorName'] as String? ?? 'Fellowship Member',
    content: content,
    toneTag: data['toneTag'] as String?,
    timestamp: timestamp,
    reactions: reactions,
  );
}
