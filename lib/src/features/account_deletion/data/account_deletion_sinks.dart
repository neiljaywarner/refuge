import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';

import '../domain/account_deletion_exception.dart';
import '../domain/account_deletion_record.dart';

/// Deterministic sink for unit tests and offline sessions.
class InMemoryAccountDeletionSink implements AccountDeletionSink {
  final Map<String, AccountDeletionRecord> records = {};

  @override
  String get name => 'memory';

  @override
  Future<void> softDelete(AccountDeletionRecord record) async {
    records[record.documentId] = record;
  }

  @override
  Future<bool> isSoftDeleted({required String userId, required String flavor}) async {
    final record = records['${flavor}_$userId'];
    return record != null && record.softDeleted && record.flavor == flavor;
  }

  @override
  Future<void> restore({
    required String userId,
    required String flavor,
    required DateTime restoredAt,
  }) async {
    final existing = records['${flavor}_$userId'];
    if (existing == null) return;
    records['${flavor}_$userId'] = AccountDeletionRecord(
      userId: existing.userId,
      displayName: existing.displayName,
      email: existing.email,
      flavor: existing.flavor,
      deletedAt: existing.deletedAt,
      deletionKind: existing.deletionKind,
      softDeleted: false,
      source: existing.source,
      accountStatus: 'active',
    );
  }
}

/// Writes `self_deleted_accounts/{flavor}_{userId}` and merges the profile.
class FirestoreAccountDeletionSink implements AccountDeletionSink, PartialAccountDeletionSink {
  FirestoreAccountDeletionSink({this.injectedFirestore, this.firebaseReady});

  static const tombstoneCollection = 'self_deleted_accounts';
  static const usersCollection = 'users';

  final FirebaseFirestore? injectedFirestore;
  final bool Function()? firebaseReady;

  @override
  String get name => 'firestore';

  FirebaseFirestore? get firestore {
    if (injectedFirestore != null) return injectedFirestore;
    try {
      final ready = firebaseReady?.call() ?? Firebase.apps.isNotEmpty;
      if (ready) return FirebaseFirestore.instance;
    } catch (_) {}
    return null;
  }

  @override
  Future<void> softDelete(AccountDeletionRecord record) async {
    final fs = firestore;
    if (fs == null) {
      throw const AccountDeletionSinkException('Cloud Firestore is not ready on this device.');
    }
    try {
      await fs
          .collection(tombstoneCollection)
          .doc(record.documentId)
          .set(record.toMap(), SetOptions(merge: true));
      await fs
          .collection(usersCollection)
          .doc(record.userId)
          .set(record.profilePatch(), SetOptions(merge: true));
    } catch (error) {
      if (error is AccountDeletionSinkException) rethrow;
      throw AccountDeletionSinkException('Firestore could not save the deletion.');
    }
  }

  @override
  Future<bool> isSoftDeleted({required String userId, required String flavor}) async {
    final fs = firestore;
    if (fs == null) return false;
    try {
      final snapshot = await fs.collection(tombstoneCollection).doc('${flavor}_$userId').get();
      final data = snapshot.data();
      final tombstoned = data != null && data['softDeleted'] == true && data['flavor'] == flavor;
      // The per-flavor tombstone alone blocks sign-in and allows restore.
      // users/{userId} is shared by every flavor, so its fields cannot decide
      // whether this flavor's account is deleted.
      return tombstoned;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> isDeletionComplete({required String userId, required String flavor}) async {
    if (!await isSoftDeleted(userId: userId, flavor: flavor)) return false;
    final fs = firestore;
    if (fs == null) return false;
    try {
      // softDelete writes the tombstone first, then the profile patch. Without
      // the profile patch the member must be able to retry both writes.
      final profile = await fs.collection(usersCollection).doc(userId).get();
      final profileData = profile.data();
      return profileData != null &&
          profileData['softDeleted'] == true &&
          profileData['flavor'] == flavor;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> restore({
    required String userId,
    required String flavor,
    required DateTime restoredAt,
  }) async {
    final fs = firestore;
    if (fs == null) {
      throw const AccountDeletionSinkException('Cloud Firestore is not ready on this device.');
    }
    final patch = AccountDeletionRecord.directoryRestorePatch(restoredAt);
    try {
      await fs.collection(tombstoneCollection).doc('${flavor}_$userId').set({
        ...patch,
        'userId': userId,
        'flavor': flavor,
      }, SetOptions(merge: true));
      await fs.collection(usersCollection).doc(userId).set(patch, SetOptions(merge: true));
    } catch (error) {
      if (error is AccountDeletionSinkException) rethrow;
      throw const AccountDeletionSinkException('Firestore could not restore the account.');
    }
  }
}
