import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:powersync/powersync.dart';

import '../../auth/domain/preprod_demo_account.dart';
import '../../reflections/data/posts_sync_providers.dart';

/// Public fellowship directory entry. The full email address is never stored.
class DirectoryMember {
  const DirectoryMember({
    required this.uid,
    required this.displayName,
    required this.handle,
    required this.tagline,
  });

  final String uid;
  final String displayName;

  /// Plus-tag only, such as `sampletag` from `member+sampletag@example.com`.
  final String handle;
  final String tagline;
}

/// Local-part plus-tag, lowercased. Returns null when the address has no tag.
///
/// The full address is never returned and must not be written to Firestore.
String? publicHandleFromEmail(String email) {
  final at = email.indexOf('@');
  if (at <= 0) return null;
  final local = email.substring(0, at);
  final plus = local.lastIndexOf('+');
  if (plus < 0 || plus >= local.length - 1) return null;
  final tag = local.substring(plus + 1).trim().toLowerCase();
  if (!RegExp(r'^[a-z0-9_]+$').hasMatch(tag)) return null;
  return tag;
}

/// Name shown in the directory and the message picker.
///
/// Firebase UI often leaves the display name empty, which the app stores as
/// "Fellowship Member". When that happens and a plus-tag exists, the tag is
/// the public name so two accounts can be told apart.
String publicDisplayName({required String displayName, required String email}) {
  final trimmed = displayName.trim();
  final handle = publicHandleFromEmail(email);
  if (handle != null && (trimmed.isEmpty || trimmed == 'Fellowship Member')) {
    return handle;
  }
  return trimmed.isEmpty ? 'Fellowship Member' : trimmed;
}

/// Checks whether a member account is eligible to be listed in public directories
/// and the direct message recipient picker (#813).
///
/// An account is eligible ONLY if:
/// 1. The account is not hidden via opt-out ([listedInDirectory] != false).
/// 2. The UID is not in [excludedUids] (banned or soft/self-deleted accounts).
/// 3. The account does not have [banned] or [softDeleted] set to true.
/// 4. The UID is not equal to [currentUserId] (if supplied).
bool isMemberEligibleForDirectory({
  required String uid,
  required Map<String, dynamic> userData,
  Set<String> excludedUids = const {},
  String? currentUserId,
}) {
  if (uid.isEmpty) return false;
  if (currentUserId != null && uid == currentUserId) return false;
  if (excludedUids.contains(uid)) return false;
  if (userData['banned'] == true || userData['softDeleted'] == true) return false;
  if (userData[MemberDirectoryStore.listedField] == false) return false;
  return true;
}

/// Signed-in members published for the message picker.
///
/// Documents live at `users/{uid}`, which production rules already allow the
/// owner to write and anyone to read. The document stores the uid, public
/// name, plus-tag handle, and tagline. The email address is never written.
class MemberDirectoryStore {
  MemberDirectoryStore({this.customFirestore});

  /// Deployed Firestore rules allow owner writes on this collection.
  static const collectionPath = 'users';

  static const listedField = 'listedInDirectory';

  final FirebaseFirestore? customFirestore;

  FirebaseFirestore? get firestore {
    if (preProdDemoSkipsFirestore || powerSyncFeedActive) return null;
    if (customFirestore != null) return customFirestore;
    try {
      if (Firebase.apps.isEmpty) return null;
      return FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  Future<void> publishSignedInMember({
    required String uid,
    required String displayName,
    required String email,
    String? tagline,
  }) async {
    if (uid.isEmpty || uid == 'guest') return;
    final fs = firestore;
    if (fs == null) return;
    final handle = publicHandleFromEmail(email) ?? '';
    final name = publicDisplayName(displayName: displayName, email: email);
    try {
      await fs.collection(collectionPath).doc(uid).set({
        'uid': uid,
        'displayName': name,
        'handle': handle,
        'tagline': (tagline ?? '').trim(),
        listedField: true,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  Stream<List<DirectoryMember>> watchDirectoryMembers({Set<String> excludedUids = const {}}) {
    final fs = firestore;
    if (fs == null) return Stream.value(const []);
    try {
      return fs.collection(collectionPath).where(listedField, isEqualTo: true).snapshots().map((
        snapshot,
      ) {
        final members = <DirectoryMember>[];
        for (final doc in snapshot.docs) {
          final data = doc.data();
          final uid = (data['uid'] as String?) ?? doc.id;
          if (!isMemberEligibleForDirectory(uid: uid, userData: data, excludedUids: excludedUids)) {
            continue;
          }
          members.add(
            DirectoryMember(
              uid: uid,
              displayName: (data['displayName'] as String?)?.trim().isNotEmpty == true
                  ? (data['displayName'] as String).trim()
                  : 'Fellowship Member',
              handle: (data['handle'] as String?)?.trim().toLowerCase() ?? '',
              tagline: (data['tagline'] as String?)?.trim() ?? '',
            ),
          );
        }
        members.sort((a, b) => a.displayName.compareTo(b.displayName));
        return members;
      });
    } catch (_) {
      return Stream.value(const []);
    }
  }
}

final memberDirectoryStoreProvider = Provider<MemberDirectoryStore>(
  (ref) => MemberDirectoryStore(),
);

/// Rebuilds directory readers when a demo session starts or ends.
final preProdDemoActiveProvider = Provider<bool>((ref) {
  void listener() => ref.invalidateSelf();
  preProdDemoSessionStore.addListener(listener);
  ref.onDispose(() => preProdDemoSessionStore.removeListener(listener));
  return preProdDemoSessionStore.isActive;
});

final directoryMembersProvider = StreamProvider<List<DirectoryMember>>((ref) {
  final demo = ref.watch(preProdDemoActiveProvider);
  if (demo || powerSyncFeedActive) {
    return watchSyncedDirectoryMembers(boundPostsSyncDatabase);
  }
  return ref.watch(memberDirectoryStoreProvider).watchDirectoryMembers();
});

/// Authors already present in the synced pre-prod post and comment tables.
Stream<List<DirectoryMember>> watchSyncedDirectoryMembers(
  PowerSyncDatabase? database, {
  Set<String> excludedUids = const {},
}) {
  if (database == null) return Stream.value(const []);
  return database.watch('SELECT id FROM belong_posts').asyncMap((_) async {
    final byUid = <String, DirectoryMember>{};
    Future<void> absorb(String sql) async {
      for (final row in await database.getAll(sql)) {
        final uid = (row['author_id'] as String?)?.trim() ?? '';
        if (uid.isEmpty || uid == kPreProdDemoUserId || excludedUids.contains(uid)) continue;
        final name = _authorName(row);
        byUid.putIfAbsent(
          uid,
          () => DirectoryMember(
            uid: uid,
            displayName: name.isEmpty ? 'Fellowship Member' : name,
            handle: '',
            tagline: '',
          ),
        );
      }
    }

    for (final sql in [
      "SELECT author_id, json_extract(data, '\$.authorName') AS author_name FROM belong_posts",
      "SELECT author_id, json_extract(data, '\$.authorName') AS author_name FROM belong_comments",
      'SELECT author_id, author_name FROM sanctuary_reflections',
      'SELECT author_id, author_name FROM sanctuary_comments',
    ]) {
      try {
        await absorb(sql);
      } on Object {
        // A table that has not synced yet must not blank the directory.
      }
    }
    await _dropIneligibleSyncedAuthors(byUid);
    final members = byUid.values.toList()..sort((a, b) => a.displayName.compareTo(b.displayName));
    return members;
  });
}

/// Drops synced authors whose user row opts out, is banned, or is soft-deleted.
///
/// A missing or unreadable user row stays listed so a permission error cannot
/// blank the directory. Demo sessions do not open Firestore.
Future<void> _dropIneligibleSyncedAuthors(Map<String, DirectoryMember> byUid) async {
  if (preProdDemoSkipsFirestore || byUid.isEmpty) return;
  FirebaseFirestore? fs;
  try {
    if (Firebase.apps.isEmpty) return;
    fs = FirebaseFirestore.instance;
  } on Object {
    return;
  }
  for (final uid in byUid.keys.toList()) {
    try {
      final doc = await fs.collection(MemberDirectoryStore.collectionPath).doc(uid).get();
      if (!doc.exists) continue;
      final data = doc.data() ?? const <String, dynamic>{};
      if (!isMemberEligibleForDirectory(uid: uid, userData: data)) {
        byUid.remove(uid);
      }
    } on Object {
      // Keep the synced author when the user row cannot be read.
    }
  }
  try {
    final bans = await fs
        .collection('soft_deleted_users')
        .where('softDeleted', isEqualTo: true)
        .get();
    for (final doc in bans.docs) {
      final uid = (doc.data()['userId'] as String?)?.trim() ?? doc.id;
      byUid.remove(uid);
    }
  } on Object {
    // Ban reads that fail must not blank the directory.
  }
}

String _authorName(Map<String, Object?> row) {
  final raw = row['author_name'];
  if (raw is String && raw.trim().isNotEmpty) return raw.trim();
  final data = row['data'];
  if (data is String && data.isNotEmpty) {
    try {
      final decoded = jsonDecode(data);
      if (decoded is Map && decoded['authorName'] is String) {
        return (decoded['authorName'] as String).trim();
      }
    } on Object {
      return '';
    }
  }
  return '';
}
