import 'package:flutter/foundation.dart';

import 'package:refuge_messages_ui/refuge_messages_ui.dart';

typedef DirectMessage = RefugeDirectMessage;

/// A conversation thread between members in the Belong community.
@immutable
class MessageThread extends RefugeMessageThread {
  const MessageThread({
    required super.id,
    required super.participantName,
    required super.avatarInitials,
    required super.previewSnippet,
    required super.lastActivity,
    super.subject,
    super.messageType,
    super.groupName,
    super.recipientNames,
    super.participantIds,
    super.recipientIds,
    super.isSample,
    super.unreadCount,
    super.isBatchedDigest,
    super.messages,
  });

  @override
  MessageThread copyWith({
    String? id,
    String? participantName,
    String? avatarInitials,
    String? previewSnippet,
    DateTime? lastActivity,
    String? subject,
    String? messageType,
    String? groupName,
    List<String>? recipientNames,
    List<String>? participantIds,
    List<String>? recipientIds,
    bool? isSample,
    int? unreadCount,
    bool? isBatchedDigest,
    List<DirectMessage>? messages,
  }) => MessageThread(
    id: id ?? this.id,
    participantName: participantName ?? this.participantName,
    avatarInitials: avatarInitials ?? this.avatarInitials,
    previewSnippet: previewSnippet ?? this.previewSnippet,
    lastActivity: lastActivity ?? this.lastActivity,
    subject: subject ?? this.subject,
    messageType: messageType ?? this.messageType,
    groupName: groupName ?? this.groupName,
    recipientNames: recipientNames ?? this.recipientNames,
    participantIds: participantIds ?? this.participantIds,
    recipientIds: recipientIds ?? this.recipientIds,
    isSample: isSample ?? this.isSample,
    unreadCount: unreadCount ?? this.unreadCount,
    isBatchedDigest: isBatchedDigest ?? this.isBatchedDigest,
    messages: messages ?? this.messages,
  );

  /// Default welcoming seed threads for Belong on the Spectrum pre-alpha.
  static List<MessageThread> sampleThreads() {
    final now = DateTime.now();
    return [
      MessageThread(
        id: 'thread-welcome',
        participantName: 'Marty & Community Team',
        avatarInitials: 'MC',
        subject: 'Welcome to Belong Fellowship',
        messageType: 'Fellowship',
        recipientNames: const ['Marty (Organizer)'],
        isSample: true,
        previewSnippet: 'Welcome to Belong on the Spectrum! Glad you are here with us.',
        lastActivity: now.subtract(const Duration(minutes: 15)),
        unreadCount: 0,
        isBatchedDigest: true,
        messages: [
          DirectMessage(
            id: 'msg-1',
            senderName: 'Marty',
            isFromMe: false,
            content: 'Welcome to Belong! Take your time exploring the spaces. No pressure to post or interact until you feel completely ready.',
            sentAt: now.subtract(const Duration(minutes: 15)),
          ),
        ],
      ),
      MessageThread(
        id: 'thread-board-games',
        participantName: 'Sensory Game Night Group',
        avatarInitials: 'SG',
        subject: 'Wingspan & Cascadia Setup',
        messageType: 'Group',
        recipientNames: const ['Alex K.', 'Hannah M.'],
        isSample: true,
        previewSnippet: 'Bringing Wingspan and Cascadia this Friday! Quiet room reserved.',
        lastActivity: now.subtract(const Duration(hours: 2)),
        unreadCount: 0,
        isBatchedDigest: true,
        messages: [
          DirectMessage(
            id: 'msg-2',
            senderName: 'Alex',
            isFromMe: false,
            content: 'Bringing Wingspan and Cascadia this Friday! Quiet room is reserved if anyone needs a quiet break.',
            sentAt: now.subtract(const Duration(hours: 2)),
          ),
        ],
      ),
      MessageThread(
        id: 'thread-quiet-cowork',
        participantName: 'Silent Co-Presence Fellowship',
        avatarInitials: 'CP',
        subject: 'Tomorrow 2 PM Coworking',
        messageType: 'Group',
        recipientNames: const ['Jordan P.'],
        isSample: true,
        previewSnippet: 'Tomorrow 2 PM: cameras optional, ambient lo-fi, zero masking.',
        lastActivity: now.subtract(const Duration(hours: 6)),
        unreadCount: 0,
        isBatchedDigest: true,
        messages: [
          DirectMessage(
            id: 'msg-3',
            senderName: 'Jordan',
            isFromMe: false,
            content: 'Tomorrow at 2 PM: cameras optional, mic muted by default, ambient lo-fi, zero masking.',
            sentAt: now.subtract(const Duration(hours: 6)),
          ),
        ],
      ),
    ];
  }
}

const Set<String> _belongSeedThreadIds = {
  'thread-welcome',
  'thread-board-games',
  'thread-quiet-cowork',
};

/// True for the Belong demo chats (welcome thread, game night, co-presence).
///
/// Identified by [MessageThread.isSample] or the known demo thread ids, not
/// by message text — a real reply can say "belong" (#1035 CodeRabbit).
bool isBelongSeedThread(MessageThread thread) {
  if (thread.isSample) return true;
  return _belongSeedThreadIds.contains(thread.id);
}

/// Drops Belong demo chats when [bema] is true. Other brands keep [threads].
List<MessageThread> threadsForBrand({required List<MessageThread> threads, required bool bema}) {
  if (!bema) return threads;
  return [
    for (final thread in threads)
      if (!isBelongSeedThread(thread)) thread,
  ];
}

/// Sample chats and sample recipients stay available on Belong in non-prod.
/// BEMA and production omit them.
bool allowBelongSampleRecipients({
  required bool includeSamples,
  required bool isProduction,
  required bool bema,
}) => includeSamples && !isProduction && !bema;

/// The thread [id] only when it is still visible for this brand.
MessageThread? eligibleThreadForBrand({
  required List<MessageThread> threads,
  required String? id,
  required bool bema,
}) {
  if (id == null) return null;
  for (final thread in threadsForBrand(threads: threads, bema: bema)) {
    if (thread.id == id) return thread;
  }
  return null;
}
