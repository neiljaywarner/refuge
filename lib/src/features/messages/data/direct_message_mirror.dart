import '../domain/stored_direct_message.dart';

/// One-way copy of a direct message. Firestore stays the copy the app reads.
///
/// Belong no longer copies direct messages to a second backend, so the default
/// mirror does nothing. Tests can still pass their own [DirectMessageMirror].
abstract class DirectMessageMirror {
  Future<void> copyMessage(StoredDirectMessage message);
}

/// Fields copied onto a spare row. Names match the Firestore document.
Map<String, Object?> directMessageMirrorFields(StoredDirectMessage message) => {
  'threadId': message.threadId,
  'senderId': message.senderId,
  'senderName': message.senderName,
  'recipientIds': message.recipientIds,
  'recipientNames': message.recipientNames,
  'participantIds': message.participantIds,
  'subject': message.subject ?? '',
  'content': message.content,
  'sentAt': message.sentAt.toIso8601String(),
};

/// Default mirror. It sends no request and returns at once, so a send never
/// waits on a second backend.
class NoopDirectMessageMirror implements DirectMessageMirror {
  const NoopDirectMessageMirror();

  @override
  Future<void> copyMessage(StoredDirectMessage message) async {}
}
