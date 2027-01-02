import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../../../core/config/app_flavor.dart';
import '../../../core/logging/app_logger.dart';
import '../../notifications/data/direct_message_push_caller.dart';
import '../../notifications/domain/refuge_notification.dart';
import '../../profile/data/member_directory_store.dart';
import '../../profile/presentation/refuge_members_directory_view.dart';
import '../domain/message_recipient.dart';
import '../domain/message_thread.dart';
import '../domain/stored_direct_message.dart';
import 'direct_message_mirror.dart';

fb_auth.User? _currentFirebaseUser() {
  try {
    if (Firebase.apps.isEmpty) return null;
    return fb_auth.FirebaseAuth.instance.currentUser;
  } catch (_) {
    return null;
  }
}

/// Result of attempting to deliver a message to Firestore.
enum DirectMessageSendOutcome { delivered, localOnly, deviceOnly }

class DirectMessageSendResult {
  const DirectMessageSendResult({
    required this.outcome,
    required this.message,
    required this.thread,
  });

  final DirectMessageSendOutcome outcome;
  final StoredDirectMessage message;
  final MessageThread thread;
}

int _dmSequence = 0;

String _nextDirectMessageId() {
  _dmSequence = (_dmSequence + 1) % 1000000;
  return 'dm-${DateTime.now().microsecondsSinceEpoch}-$_dmSequence';
}

/// Loads recipients, persists direct messages, and builds inbox threads (#441).
abstract class DirectMessageMailbox {
  Future<List<MessageRecipient>> loadDirectory({
    required bool includeSamples,
    required bool isProduction,
  });

  Future<List<MessageThread>> loadThreads(String currentUserId);

  /// Live threads for [currentUserId] (#1361).
  ///
  /// Emits the current threads first, then again whenever a message this member
  /// takes part in is added, changed, or removed, so an open thread shows an
  /// incoming message without a reload.
  Stream<List<MessageThread>> watchThreads(String currentUserId);

  Future<DirectMessageSendResult> sendMessage({
    required String senderId,
    required String senderName,
    required List<MessageRecipient> recipients,
    required String content,
    String? subject,
    String? groupName,
    String? existingThreadId,
    List<DirectMessage>? existingMessages,
  });

  List<RefugeNotification> notificationsForUser({
    required String currentUserId,
    required List<RefugeNotification> existing,
  });

  /// Permanently removes messages this sender wrote. Used by a Circle-style ban.
  Future<int> deleteBySender({required String senderId, required String senderName});
}

class InMemoryDirectMessageMailbox implements DirectMessageMailbox {
  InMemoryDirectMessageMailbox({
    Map<String, StoredDirectMessage>? seed,
    Map<String, Map<String, dynamic>>? seedUsers,
    Set<String>? excludedUids,
  }) : _messages = {...?seed},
       _users = {...?seedUsers},
       _excludedUids = {...?excludedUids};

  final Map<String, StoredDirectMessage> _messages;
  final Map<String, Map<String, dynamic>> _users;
  final Set<String> _excludedUids;
  final StreamController<void> _changes = StreamController<void>.broadcast();

  void _notifyChanged() {
    if (!_changes.isClosed) _changes.add(null);
  }

  @override
  Stream<List<MessageThread>> watchThreads(String currentUserId) {
    late final StreamController<List<MessageThread>> controller;
    StreamSubscription<void>? changes;
    var loading = false;
    var reloadQueued = false;

    // Reload one at a time so an older load never lands after a newer one.
    Future<void> reload() async {
      if (loading) {
        reloadQueued = true;
        return;
      }
      loading = true;
      try {
        do {
          reloadQueued = false;
          final threads = await loadThreads(currentUserId);
          if (!controller.isClosed) controller.add(threads);
        } while (reloadQueued && !controller.isClosed);
      } finally {
        loading = false;
      }
    }

    controller = StreamController<List<MessageThread>>(
      onListen: () {
        // Listen before the first load so a change during it is not lost.
        changes = _changes.stream.listen((_) => unawaited(reload()));
        unawaited(reload());
      },
      onCancel: () => changes?.cancel(),
    );
    return controller.stream;
  }

  void seedUser(String uid, Map<String, dynamic> data) {
    _users[uid] = data;
  }

  void banUser(String uid) {
    _excludedUids.add(uid);
  }

  void excludeUid(String uid) {
    _excludedUids.add(uid);
  }

  void cacheMessage(StoredDirectMessage message) {
    _messages[message.id] = message;
    _notifyChanged();
  }

  @override
  Future<List<MessageRecipient>> loadDirectory({
    required bool includeSamples,
    required bool isProduction,
  }) async {
    final currentId = _currentFirebaseUser()?.uid;
    final real = <MessageRecipient>[];
    for (final entry in _users.entries) {
      if (!isMemberEligibleForDirectory(
        uid: entry.key,
        userData: entry.value,
        excludedUids: _excludedUids,
        currentUserId: currentId,
      )) {
        continue;
      }
      real.add(MessageRecipient.fromFirestoreUser(entry.key, entry.value));
    }
    real.sort((a, b) => a.name.compareTo(b.name));
    if (real.isNotEmpty) return real;
    if (isProduction || !includeSamples) return real;
    return kDevFellowshipMembers.map(MessageRecipient.fromDevMember).toList();
  }

  @override
  Future<List<MessageThread>> loadThreads(String currentUserId) async {
    final docs = _messages.values.where((m) => m.participantIds.contains(currentUserId)).toList();
    return _threadsFromMessages(docs, currentUserId);
  }

  @override
  Future<DirectMessageSendResult> sendMessage({
    required String senderId,
    required String senderName,
    required List<MessageRecipient> recipients,
    required String content,
    String? subject,
    String? groupName,
    String? existingThreadId,
    List<DirectMessage>? existingMessages,
  }) async {
    final recipientIds = recipients.where((r) => !r.isSample).map((r) => r.id).toList();
    final allSample = recipients.every((r) => r.isSample);
    final participantIds = <String>{if (!allSample) senderId, ...recipientIds}.toList();
    final threadId = (existingThreadId != null && existingThreadId.trim().isNotEmpty)
        ? existingThreadId.trim()
        : (allSample
              ? 'thread-local-${DateTime.now().millisecondsSinceEpoch}'
              : StoredDirectMessage.computeThreadId(participantIds));
    final normalizedGroupName = (groupName != null && groupName.trim().isNotEmpty)
        ? groupName.trim()
        : null;
    final id = _nextDirectMessageId();
    final message = StoredDirectMessage(
      id: id,
      threadId: threadId,
      senderId: allSample ? 'local-sender' : senderId,
      senderName: senderName,
      recipientIds: allSample ? recipients.map((r) => r.id).toList() : recipientIds,
      recipientNames: recipients.map((r) => r.name).toList(),
      participantIds: allSample ? [senderId, ...recipients.map((r) => r.id)] : participantIds,
      subject: subject,
      groupName: normalizedGroupName,
      content: content,
      sentAt: DateTime.now(),
    );
    if (!allSample) {
      _messages[id] = message;
      _notifyChanged();
    }
    final thread = _threadForMessage(
      message,
      senderId,
      recipients,
      previousMessages: existingMessages,
    );
    return DirectMessageSendResult(
      outcome: allSample ? DirectMessageSendOutcome.localOnly : DirectMessageSendOutcome.delivered,
      message: message,
      thread: thread,
    );
  }

  @override
  List<RefugeNotification> notificationsForUser({
    required String currentUserId,
    required List<RefugeNotification> existing,
  }) {
    final byId = {for (final n in existing) n.id: n};
    for (final msg in _messages.values) {
      if (!msg.recipientIds.contains(currentUserId)) continue;
      if (msg.senderId == currentUserId) continue;
      final notifId = 'dm-${msg.id}';
      final prior = byId[notifId];
      byId[notifId] = RefugeNotification(
        id: notifId,
        type: RefugeNotificationType.directMessage,
        authorName: msg.senderName,
        postTitle: 'Direct Message',
        commentSnippet: msg.content,
        conversationId: msg.threadId,
        timestamp: msg.sentAt,
        isRead: prior?.isRead ?? false,
      );
    }
    final merged = byId.values.toList()..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return merged;
  }

  @override
  Future<int> deleteBySender({required String senderId, required String senderName}) async {
    final id = senderId.trim();
    final name = senderName.trim().toLowerCase();
    final before = _messages.length;
    _messages.removeWhere(
      (_, message) =>
          (id.isNotEmpty && message.senderId == id) ||
          (name.isNotEmpty && message.senderName.trim().toLowerCase() == name),
    );
    final removed = before - _messages.length;
    if (removed > 0) _notifyChanged();
    return removed;
  }
}

class FirestoreDirectMessageMailbox implements DirectMessageMailbox {
  FirestoreDirectMessageMailbox({
    FirebaseFirestore? firestore,
    DirectMessageMirror? mirror,
    this.isProduction = false,
  }) : _firestore = firestore,
       _mirror = mirror ?? AppwriteFunctionDirectMessageMirror();

  final FirebaseFirestore? _firestore;
  final DirectMessageMirror _mirror;
  final bool isProduction;
  final InMemoryDirectMessageMailbox _offline = InMemoryDirectMessageMailbox();

  static const collection = 'direct_messages';
  static const sendTimeout = Duration(seconds: 8);

  FirebaseFirestore? get _db {
    if (_firestore != null) return _firestore;
    try {
      if (Firebase.apps.isNotEmpty) return FirebaseFirestore.instance;
    } catch (_) {}
    return null;
  }

  @override
  Future<List<MessageRecipient>> loadDirectory({
    required bool includeSamples,
    required bool isProduction,
  }) async {
    final db = _db;
    final user = _currentFirebaseUser();
    if (db == null || (user == null && _firestore == null)) {
      return _offline.loadDirectory(includeSamples: includeSamples, isProduction: isProduction);
    }
    try {
      final excludedIds = <String>{};
      for (final col in const ['banned_uids', 'soft_deleted_users', 'self_deleted_accounts']) {
        try {
          final snap = await db.collection(col).get();
          for (final doc in snap.docs) {
            excludedIds.add(doc.id);
          }
        } catch (_) {}
      }

      final snap = await db.collection('users').get();
      final real = <MessageRecipient>[];
      for (final doc in snap.docs) {
        final data = doc.data();
        if (!isMemberEligibleForDirectory(
          uid: doc.id,
          userData: data,
          excludedUids: excludedIds,
          currentUserId: user?.uid,
        )) {
          continue;
        }
        real.add(MessageRecipient.fromFirestoreUser(doc.id, data));
      }
      real.sort((a, b) => a.name.compareTo(b.name));
      if (real.isNotEmpty) return real;
      if (isProduction || !includeSamples) return real;
      return kDevFellowshipMembers.map(MessageRecipient.fromDevMember).toList();
    } catch (_) {
      return _offline.loadDirectory(includeSamples: includeSamples, isProduction: isProduction);
    }
  }

  @override
  Future<List<MessageThread>> loadThreads(String currentUserId) async {
    final db = _db;
    if (db == null) {
      return _offline.loadThreads(currentUserId);
    }
    try {
      final snap = await db
          .collection(collection)
          .where('participantIds', arrayContains: currentUserId)
          .get();
      final messages = snap.docs.map((d) => StoredDirectMessage.fromMap(d.id, d.data())).toList();
      return _threadsFromMessages(messages, currentUserId);
    } catch (_) {
      return _offline.loadThreads(currentUserId);
    }
  }

  @override
  Stream<List<MessageThread>> watchThreads(String currentUserId) {
    final db = _db;
    if (db == null) {
      return _offline.watchThreads(currentUserId);
    }
    return db
        .collection(collection)
        .where('participantIds', arrayContains: currentUserId)
        .snapshots()
        .map((snap) {
          final messages = snap.docs
              .map((d) => StoredDirectMessage.fromMap(d.id, d.data()))
              .toList();
          return _threadsFromMessages(messages, currentUserId);
        });
  }

  @override
  Future<DirectMessageSendResult> sendMessage({
    required String senderId,
    required String senderName,
    required List<MessageRecipient> recipients,
    required String content,
    String? subject,
    String? groupName,
    String? existingThreadId,
    List<DirectMessage>? existingMessages,
  }) async {
    final allSample = recipients.every((r) => r.isSample);
    if (allSample) {
      return _offline.sendMessage(
        senderId: senderId,
        senderName: senderName,
        recipients: recipients,
        content: content,
        subject: subject,
        groupName: groupName,
        existingThreadId: existingThreadId,
        existingMessages: existingMessages,
      );
    }

    final recipientIds = recipients.map((r) => r.id).toList();
    final participantIds = <String>{senderId, ...recipientIds}.toList();
    final threadId = (existingThreadId != null && existingThreadId.trim().isNotEmpty)
        ? existingThreadId.trim()
        : StoredDirectMessage.computeThreadId(participantIds);
    final normalizedGroupName = (groupName != null && groupName.trim().isNotEmpty)
        ? groupName.trim()
        : null;
    final id = _nextDirectMessageId();
    final message = StoredDirectMessage(
      id: id,
      threadId: threadId,
      senderId: senderId,
      senderName: senderName,
      recipientIds: recipientIds,
      recipientNames: recipients.map((r) => r.name).toList(),
      participantIds: participantIds,
      subject: subject,
      groupName: normalizedGroupName,
      content: content,
      sentAt: DateTime.now(),
    );
    final thread = _threadForMessage(
      message,
      senderId,
      recipients,
      previousMessages: existingMessages,
    );

    final db = _db;
    if (db == null) {
      return DirectMessageSendResult(
        outcome: DirectMessageSendOutcome.deviceOnly,
        message: message,
        thread: thread,
      );
    }

    try {
      // This write is what the calm-email Cloud Function watches
      // (`functions/src/index.js`). Sample threads and device-only sends
      // return before here, so they are not emailed.
      await db.collection(collection).doc(id).set(message.toMap()).timeout(sendTimeout);
      // Id-only index so an organizer can erase this message without reading
      // every direct message. A modified client can skip this write. Messages
      // sent before the index existed are not listed here.
      try {
        await db
            .collection('users')
            .doc(senderId)
            .collection(sentMessageIndexCollection)
            .doc(id)
            .set({'messageId': id, 'senderId': senderId})
            .timeout(sendTimeout);
      } catch (error, stack) {
        talker.handle(error, stack, 'Sent-message index write failed');
      }
      // Keep the row on this device too. The recipient's bell can show it
      // in the same session when the Firestore read is not deployed yet.
      _offline.cacheMessage(message);
      await _copyToMirror(message);
      if (shouldRequestDirectMessagePush(DirectMessageSendOutcome.delivered.name)) {
        unawaited(requestDirectMessagePush(id));
      }
      return DirectMessageSendResult(
        outcome: DirectMessageSendOutcome.delivered,
        message: message,
        thread: thread,
      );
    } catch (e, st) {
      debugPrint('Direct message Firestore write failed: $e\n$st');
      _offline.cacheMessage(message);
      return DirectMessageSendResult(
        outcome: DirectMessageSendOutcome.deviceOnly,
        message: message,
        thread: thread,
      );
    }
  }

  @override
  List<RefugeNotification> notificationsForUser({
    required String currentUserId,
    required List<RefugeNotification> existing,
  }) => _offline.notificationsForUser(currentUserId: currentUserId, existing: existing);

  /// Copies the stored message. A down mirror does not undo the Firestore write.
  Future<void> _copyToMirror(StoredDirectMessage message) async {
    try {
      await _mirror.copyMessage(message).timeout(const Duration(seconds: 2));
    } catch (error, stack) {
      talker.handle(error, stack, 'Direct message mirror failed');
    }
  }

  Future<void> hydrateFromFirestore(String currentUserId) async {
    final db = _db;
    if (db == null) return;
    try {
      final snap = await db
          .collection(collection)
          .where('participantIds', arrayContains: currentUserId)
          .get();
      for (final doc in snap.docs) {
        _offline.cacheMessage(StoredDirectMessage.fromMap(doc.id, doc.data()));
      }
    } catch (_) {}
  }

  @override
  Future<int> deleteBySender({required String senderId, required String senderName}) async {
    final removedOffline = await _offline.deleteBySender(
      senderId: senderId,
      senderName: senderName,
    );
    final db = _db;
    if (db == null) return removedOffline;
    var removed = removedOffline;
    final ids = <String>{};
    Object? indexFailure;
    final id = senderId.trim();
    if (id.isNotEmpty) {
      try {
        final index = await db
            .collection('users')
            .doc(id)
            .collection(sentMessageIndexCollection)
            .get();
        ids.addAll(index.docs.map((doc) => doc.id));
      } catch (error, stack) {
        indexFailure = error;
        talker.handle(error, stack, 'Sent-message index read failed');
      }
    }
    var queryDenied = false;
    try {
      final byId = id.isEmpty
          ? null
          : await db.collection(collection).where('senderId', isEqualTo: id).get();
      final byName = senderName.trim().isEmpty
          ? null
          : await db.collection(collection).where('senderName', isEqualTo: senderName).get();
      for (final doc in {...?byId?.docs, ...?byName?.docs}) {
        ids.add(doc.id);
      }
    } catch (error, stack) {
      queryDenied = true;
      talker.handle(
        error,
        stack,
        'Direct message query by sender was denied; using the sent-message index',
      );
      if (ids.isEmpty) {
        throw indexFailure ?? error;
      }
    }
    for (final messageId in ids) {
      await db.collection(collection).doc(messageId).delete();
      if (id.isNotEmpty) {
        try {
          await db
              .collection('users')
              .doc(id)
              .collection(sentMessageIndexCollection)
              .doc(messageId)
              .delete();
        } catch (error, stack) {
          talker.handle(error, stack, 'Sent-message index delete failed');
        }
      }
      removed++;
    }
    if (queryDenied && ids.isEmpty && indexFailure != null) {
      throw indexFailure;
    }
    return removed;
  }
}

/// Subcollection of message ids only. Organizers read this during a ban erase.
/// It does not store message bodies.
const sentMessageIndexCollection = 'sent_message_ids';

List<MessageThread> _threadsFromMessages(List<StoredDirectMessage> messages, String currentUserId) {
  final byThread = <String, List<StoredDirectMessage>>{};
  for (final msg in messages) {
    byThread.putIfAbsent(msg.threadId, () => []).add(msg);
  }
  final threads = <MessageThread>[];
  for (final entry in byThread.entries) {
    final sorted = [...entry.value]..sort((a, b) => a.sentAt.compareTo(b.sentAt));
    final last = sorted.last;
    final groupName = sorted.reversed
        .map((m) => m.groupName)
        .firstWhere((g) => g != null && g.trim().isNotEmpty, orElse: () => null);
    final otherNames = last.participantIds.where((id) => id != currentUserId).map((id) {
      final match = sorted.reversed.firstWhere(
        (m) => m.senderId == id || m.recipientIds.contains(id),
        orElse: () => last,
      );
      if (match.senderId == id) return match.senderName;
      final idx = match.recipientIds.indexOf(id);
      if (idx >= 0 && idx < match.recipientNames.length) {
        return match.recipientNames[idx];
      }
      return 'Fellow Member';
    }).toList();
    final fallbackTitle = otherNames.isEmpty
        ? 'Fellow Member'
        : otherNames.length == 1
        ? otherNames.first
        : '${otherNames.first} & ${otherNames.length - 1} others';
    final participantName = (groupName != null && groupName.trim().isNotEmpty)
        ? groupName.trim()
        : fallbackTitle;
    final initials = participantName.isNotEmpty
        ? MessageRecipient(id: 'x', name: participantName, tagline: '').initials
        : 'B';
    final otherIds = last.participantIds.where((id) => id != currentUserId).toList();
    threads.add(
      MessageThread(
        id: entry.key,
        participantName: participantName,
        avatarInitials: initials,
        subject: last.subject,
        messageType: (otherNames.length > 1 || (groupName != null && groupName.trim().isNotEmpty))
            ? 'Group'
            : 'Direct',
        groupName: groupName,
        recipientNames: otherNames,
        participantIds: last.participantIds,
        recipientIds: otherIds,
        previewSnippet: last.content,
        lastActivity: last.sentAt,
        messages: [
          for (final m in sorted)
            DirectMessage(
              id: m.id,
              senderName: m.senderId == currentUserId ? 'You' : m.senderName,
              isFromMe: m.senderId == currentUserId,
              content: m.content,
              sentAt: m.sentAt,
            ),
        ],
      ),
    );
  }
  threads.sort((a, b) => b.lastActivity.compareTo(a.lastActivity));
  return threads;
}

MessageThread _threadForMessage(
  StoredDirectMessage message,
  String senderId,
  List<MessageRecipient> recipients, {
  List<DirectMessage>? previousMessages,
}) {
  final fallbackTitle = recipients.isEmpty
      ? 'Fellow Member'
      : recipients.length == 1
      ? recipients.first.name
      : '${recipients.first.name} & ${recipients.length - 1} others';
  final groupName = message.groupName;
  final participantName = (groupName != null && groupName.trim().isNotEmpty)
      ? groupName.trim()
      : fallbackTitle;
  final initials = participantName.isNotEmpty
      ? MessageRecipient(id: 'x', name: participantName, tagline: '').initials
      : (recipients.isNotEmpty ? recipients.first.initials : 'B');
  final newMsg = DirectMessage(
    id: message.id,
    senderName: 'You',
    isFromMe: true,
    content: message.content,
    sentAt: message.sentAt,
  );
  return MessageThread(
    id: message.threadId,
    participantName: participantName,
    avatarInitials: initials,
    subject: message.subject,
    messageType: (recipients.length > 1 || (groupName != null && groupName.trim().isNotEmpty))
        ? 'Group'
        : 'Direct',
    groupName: groupName,
    recipientNames: recipients.map((r) => r.name).toList(),
    participantIds: message.participantIds,
    recipientIds: message.recipientIds,
    previewSnippet: message.content,
    lastActivity: message.sentAt,
    messages: [if (previousMessages != null) ...previousMessages, newMsg],
  );
}

DirectMessageMailbox createDirectMessageMailbox({AppFlavor flavor = AppFlavor.dev}) =>
    FirestoreDirectMessageMailbox(isProduction: flavor.isProduction);
