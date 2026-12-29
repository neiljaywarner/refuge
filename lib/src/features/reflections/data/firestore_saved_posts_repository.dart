import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';

import '../domain/saved_posts_repository.dart';
import '../../auth/domain/preprod_demo_account.dart';

const _savedPostsTimeout = Duration(seconds: 2);

/// Firestore adapter for `users/{uid}/saved_posts/{postId}`. Default production path.
///
/// Tests inject [customFirestore]. Unavailable Firestore or an empty uid returns
/// empty reads and no-ops writes, matching [SavedPostsStore]'s swallowed errors.
class FirestoreSavedPostsRepository implements SavedPostsRepository {
  FirestoreSavedPostsRepository({this.customFirestore});

  final FirebaseFirestore? customFirestore;

  FirebaseFirestore? get _firestore {
    if (preProdDemoSessionStore.isActive) return null;
    if (customFirestore != null) return customFirestore;
    try {
      if (Firebase.apps.isNotEmpty) return FirebaseFirestore.instance;
    } catch (_) {}
    return null;
  }

  CollectionReference<Map<String, dynamic>>? _collection(String uid) {
    final fs = _firestore;
    final owner = uid.trim();
    if (fs == null || owner.isEmpty) return null;
    return fs.collection('users').doc(owner).collection('saved_posts');
  }

  @override
  Future<Set<String>> readSavedIds(String uid) async {
    final collection = _collection(uid);
    if (collection == null) return <String>{};
    try {
      final snap = await collection.get().timeout(_savedPostsTimeout);
      return {
        for (final doc in snap.docs)
          if (doc.id.trim().isNotEmpty) doc.id,
      };
    } catch (_) {
      return <String>{};
    }
  }

  @override
  Future<List<SavedPostSnapshot>> readSavedSnapshots(String uid) =>
      _readSnapshots(uid, failClosed: false);

  Future<List<SavedPostSnapshot>> _readSnapshots(String uid, {required bool failClosed}) async {
    final collection = _collection(uid);
    if (collection == null) {
      if (failClosed) throw StateError('saved_posts read unavailable');
      return const [];
    }
    try {
      final snap = await collection.get().timeout(_savedPostsTimeout);
      return [
        for (final doc in snap.docs)
          SavedPostSnapshot(
            postId: (doc.data()['id'] ?? doc.id).toString(),
            data: {...doc.data(), 'id': doc.data()['id'] ?? doc.id, 'isSaved': true},
            savedAt: readSavedAt(doc.data()['savedAt']),
          ),
      ];
    } catch (_) {
      if (failClosed) rethrow;
      return const [];
    }
  }

  @override
  Future<void> save({
    required String uid,
    required String postId,
    required Map<String, dynamic> data,
  }) async {
    final collection = _collection(uid);
    if (collection == null || postId.trim().isEmpty) return;
    try {
      await collection
          .doc(postId)
          .set({
            ...data,
            'id': postId,
            'isSaved': true,
            'savedAt': data['savedAt'] ?? DateTime.now().toUtc().toIso8601String(),
          }, SetOptions(merge: true))
          .timeout(_savedPostsTimeout);
    } catch (_) {}
  }

  @override
  Future<void> remove({required String uid, required String postId}) async {
    final collection = _collection(uid);
    if (collection == null || postId.trim().isEmpty) return;
    try {
      await collection.doc(postId).delete().timeout(_savedPostsTimeout);
    } catch (_) {}
  }

  @override
  Future<SavedPostsChecksum> aggregateChecksum(String uid) async =>
      checksumSavedPosts(await _readSnapshots(uid, failClosed: true));
}
