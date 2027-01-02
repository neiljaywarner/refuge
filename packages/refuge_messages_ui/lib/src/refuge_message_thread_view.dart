import 'package:flutter/material.dart';

/// Relative or calendar label shared by posts, message threads, and direct
/// messages.
///
/// "Just now", "15m ago", "2 hrs ago", "3 days ago", or a calendar day such as
/// "Oct 20". Posts, message threads, and direct messages share this label.
String refugeRelativeDate(DateTime when, [DateTime? clockNow]) {
  final now = clockNow ?? DateTime.now();
  final diff = now.difference(when);

  if (diff.isNegative || diff.inSeconds < 60) {
    return 'Just now';
  }
  if (diff.inMinutes < 60) {
    return '${diff.inMinutes}m ago';
  }
  if (diff.inHours < 24) {
    final h = diff.inHours;
    return '$h hr${h == 1 ? '' : 's'} ago';
  }
  if (diff.inDays < 7) {
    final d = diff.inDays;
    return '$d day${d == 1 ? '' : 's'} ago';
  }

  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final month = months[when.month - 1];
  final day = when.day;
  return '$month $day';
}

/// Represents a single message exchange in a direct message thread.
@immutable
class RefugeDirectMessage {
  const RefugeDirectMessage({
    required this.id,
    required this.senderName,
    required this.isFromMe,
    required this.content,
    required this.sentAt,
  });

  final String id;
  final String senderName;
  final bool isFromMe;
  final String content;
  final DateTime sentAt;

  /// Same relative or calendar label as [RefugeMessageThread.formattedDate],
  /// using this message's [sentAt].
  String formattedDate([DateTime? clockNow]) => refugeRelativeDate(sentAt, clockNow);
}

/// A conversation thread between community members.
@immutable
class RefugeMessageThread {
  const RefugeMessageThread({
    required this.id,
    required this.participantName,
    required this.avatarInitials,
    required this.previewSnippet,
    required this.lastActivity,
    this.subject,
    this.messageType = 'Direct',
    this.groupName,
    this.recipientNames = const [],
    this.participantIds = const [],
    this.recipientIds = const [],
    this.isSample = false,
    this.unreadCount = 0,
    this.isBatchedDigest = true,
    this.messages = const [],
  });

  final String id;
  final String participantName;
  final String avatarInitials;
  final String previewSnippet;
  final DateTime lastActivity;
  final String? subject;
  final String? messageType;
  final String? groupName;
  final List<String> recipientNames;
  final List<String> participantIds;
  final List<String> recipientIds;
  final bool isSample;
  final int unreadCount;
  final bool isBatchedDigest;
  final List<RefugeDirectMessage> messages;

  bool get isGroup =>
      messageType == 'Group' ||
      participantIds.length > 2 ||
      recipientNames.length > 1 ||
      (groupName != null && groupName!.trim().isNotEmpty);

  String get displayTitle =>
      (groupName != null && groupName!.trim().isNotEmpty) ? groupName!.trim() : participantName;

  /// Returns friendly relative date formatting:
  /// e.g. "Just now", "15m ago", "2 hrs ago", "3 days ago", "Sep 7".
  String formattedDate([DateTime? clockNow]) => refugeRelativeDate(lastActivity, clockNow);

  RefugeMessageThread copyWith({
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
    List<RefugeDirectMessage>? messages,
  }) => RefugeMessageThread(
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
}

/// One open conversation: message history and the reply bar.
class RefugeMessageThreadView extends StatelessWidget {
  const RefugeMessageThreadView({
    super.key,
    required this.thread,
    required this.replyController,
    required this.onSendReply,
    required this.onBack,
  });

  final RefugeMessageThread thread;
  final TextEditingController replyController;
  final VoidCallback onSendReply;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final toolbarHeight = textScale <= 1 ? kToolbarHeight : textScale * 28 + 20;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: toolbarHeight < kToolbarHeight ? kToolbarHeight : toolbarHeight,
        leading: IconButton(
          key: const Key('back-to-messages-list'),
          icon: const Icon(Icons.arrow_back),
          onPressed: onBack,
        ),
        title: Row(
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.12),
              child: Text(
                thread.avatarInitials,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                mainAxisSize: .min,
                children: [
                  Text(
                    thread.displayTitle,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (thread.subject != null)
                    Text(
                      thread.subject!,
                      style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          // Message History
          Expanded(
            child: ListView.builder(
              padding: const .all(16),
              itemCount: thread.messages.length,
              itemBuilder: (context, index) {
                final msg = thread.messages[index];
                return Align(
                  alignment: msg.isFromMe ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const .only(bottom: 10),
                    padding: const .symmetric(horizontal: 14, vertical: 10),
                    constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
                    decoration: BoxDecoration(
                      color: msg.isFromMe
                          ? theme.colorScheme.primary
                          : theme.colorScheme.surfaceContainerHighest,
                      borderRadius: .circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: .start,
                      mainAxisSize: .min,
                      children: [
                        if (!msg.isFromMe && thread.isGroup) ...[
                          Text(
                            msg.senderName,
                            key: Key('dm_sender_label_${msg.id}'),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                          const SizedBox(height: 3),
                        ],
                        Text(
                          msg.content,
                          style: TextStyle(
                            color: msg.isFromMe
                                ? theme.colorScheme.onPrimary
                                : theme.colorScheme.onSurface,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          msg.formattedDate(),
                          key: Key('direct_message_timestamp_${msg.id}'),
                          style: TextStyle(
                            color: msg.isFromMe
                                ? theme.colorScheme.onPrimary.withValues(alpha: 0.7)
                                : theme.colorScheme.onSurfaceVariant,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          // Reply Input Bar
          Container(
            padding: const .all(10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              border: Border(top: BorderSide(color: Colors.grey.shade200)),
            ),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('reply-message-field'),
                      controller: replyController,
                      decoration: InputDecoration(
                        hintText: 'Type a calm reply...',
                        hintStyle: TextStyle(color: Colors.grey.shade500, fontSize: 13),
                        filled: true,
                        fillColor: const Color(0xFFF7F9FA),
                        contentPadding: const .symmetric(horizontal: 14, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: .circular(20),
                          borderSide: BorderSide(color: Colors.grey.shade300),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: .circular(20),
                          borderSide: BorderSide(color: Colors.grey.shade200),
                        ),
                      ),
                      onSubmitted: (_) => onSendReply(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    key: const Key('send-reply-button'),
                    icon: Icon(Icons.send_rounded, color: theme.colorScheme.primary),
                    onPressed: onSendReply,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
