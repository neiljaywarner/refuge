import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import 'refuge_message_thread_view.dart';

/// Direct Messages inbox: search, conversation list, and the open conversation.
///
/// The host owns [threads] and [activeThread] so it can load, persist, and
/// deep link. A [T] subclass must override `copyWith` to return a [T].
class RefugeMessagesInbox<T extends RefugeMessageThread> extends HookWidget {
  const RefugeMessagesInbox({
    super.key,
    required this.threads,
    required this.activeThread,
    required this.onNewMessage,
    this.onReplySent,
    this.onBackToHome,
    this.isVisible,
    this.simplified = false,
    this.listBottomClearance = 24,
  });

  final ValueNotifier<List<T>> threads;
  final ValueNotifier<T?> activeThread;
  final VoidCallback onNewMessage;

  /// Called after a reply is on screen. [current] is the thread before it.
  final Future<void> Function(T current, String text)? onReplySent;
  final VoidCallback? onBackToHome;
  final bool Function(T thread)? isVisible;

  /// Larger empty and header text, and no digest banner.
  final bool simplified;

  /// Space under the last row so it scrolls clear of the bars below (#932).
  final double listBottomClearance;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    useListenable(threads);
    useListenable(activeThread);
    final calmDigestEnabled = useState(true);
    final searchQuery = useState('');
    final searchController = useTextEditingController();
    final replyController = useTextEditingController();

    // Filter threads by search query across sender name, group name, subject, and preview
    final filteredThreads = threads.value.where(isVisible ?? (_) => true).where((t) {
      final q = searchQuery.value.trim().toLowerCase();
      if (q.isEmpty) return true;
      final nameMatch =
          t.participantName.toLowerCase().contains(q) || t.displayTitle.toLowerCase().contains(q);
      final subjectMatch = (t.subject ?? '').toLowerCase().contains(q);
      final snippetMatch = t.previewSnippet.toLowerCase().contains(q);
      return nameMatch || subjectMatch || snippetMatch;
    }).toList();

    Future<void> sendReply() async {
      final text = replyController.text.trim();
      if (text.isEmpty || activeThread.value == null) return;

      final current = activeThread.value!;
      final now = DateTime.now();
      final newMsg = RefugeDirectMessage(
        id: 'msg-${now.microsecondsSinceEpoch}',
        senderName: 'You',
        isFromMe: true,
        content: text,
        sentAt: now,
      );

      final updatedMessages = [...current.messages, newMsg];
      final updatedThread = current.copyWith(
        messages: updatedMessages,
        previewSnippet: text,
        lastActivity: now,
        unreadCount: 0,
      ) as T;

      threads.value = threads.value
          .map((t) => t.id == updatedThread.id ? updatedThread : t)
          .toList();
      activeThread.value = updatedThread;
      replyController.clear();

      await onReplySent?.call(current, text);
    }

    if (activeThread.value != null) {
      return RefugeMessageThreadView(
        thread: activeThread.value!,
        replyController: replyController,
        onSendReply: sendReply,
        onBack: () => activeThread.value = null,
      );
    }

    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final toolbarHeight = textScale <= 1 ? kToolbarHeight : textScale * 22 + 24;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: toolbarHeight < kToolbarHeight ? kToolbarHeight : toolbarHeight,
        title: const Text('Direct Messages', maxLines: 1, overflow: TextOverflow.ellipsis),
        leading: onBackToHome != null
            ? IconButton(
                key: const Key('messages-back-button'),
                icon: const Icon(Icons.arrow_back),
                onPressed: onBackToHome,
              )
            : null,
        actions: [
          // Cute & clear Add Msg icon button
          IconButton(
            key: const Key('add_new_message_button'),
            tooltip: 'New Message',
            icon: const Icon(Icons.maps_ugc_rounded, size: 23),
            onPressed: onNewMessage,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        crossAxisAlignment: .stretch,
        children: [
          // Search Messages Bar
          Padding(
            padding: const .fromLTRB(14, 8, 14, 4),
            child: TextField(
              key: const Key('search_messages_input'),
              controller: searchController,
              decoration: InputDecoration(
                hintText: 'Search messages, subjects, or members...',
                hintStyle: TextStyle(fontSize: 12.5, color: Colors.grey.shade500),
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: searchQuery.value.isNotEmpty
                    ? IconButton(
                        key: const Key('clear_search_messages_button'),
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          searchController.clear();
                          searchQuery.value = '';
                        },
                      )
                    : null,
                isDense: true,
                filled: true,
                fillColor: theme.cardColor,
                contentPadding: const .symmetric(horizontal: 12, vertical: 8),
                border: OutlineInputBorder(
                  borderRadius: .circular(12),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: .circular(12),
                  borderSide: BorderSide(color: theme.dividerColor.withValues(alpha: 0.15)),
                ),
              ),
              onChanged: (val) => searchQuery.value = val,
            ),
          ),

          if (!simplified)
            // Calm Digest Banner
            Container(
              margin: const .fromLTRB(14, 6, 14, 6),
              padding: const .symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: theme.brightness == Brightness.dark
                    ? theme.colorScheme.surfaceContainerHighest
                    : const Color(0xFFF3F7F5),
                borderRadius: .circular(10),
                border: Border.all(
                  color: theme.brightness == Brightness.dark
                      ? theme.dividerColor
                      : const Color(0xFFDCECE4),
                ),
              ),
              child: Row(
                children: [
                  Icon(Icons.spa_outlined, color: theme.colorScheme.primary, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Calm Batched Digest is ${calmDigestEnabled.value ? "Active (quiet daily summary)" : "Disabled (realtime alerts)"}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurface,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Switch.adaptive(
                    value: calmDigestEnabled.value,
                    activeTrackColor: theme.colorScheme.primary,
                    onChanged: (val) => calmDigestEnabled.value = val,
                  ),
                ],
              ),
            ),

          // Conversation List Header
          Padding(
            padding: const .fromLTRB(16, 4, 16, 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Conversations',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: simplified ? 16 : null,
                      fontWeight: FontWeight.bold,
                      color: simplified ? theme.colorScheme.onSurface : Colors.grey.shade600,
                    ),
                  ),
                ),
                if (!(simplified && filteredThreads.isEmpty)) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      '${filteredThreads.length} conversation${filteredThreads.length == 1 ? '' : 's'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: simplified ? 16 : 11,
                        color: simplified ? theme.colorScheme.onSurface : Colors.grey.shade500,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Thread List
          Expanded(
            child: filteredThreads.isEmpty
                ? Center(
                    child: Padding(
                      padding: const .all(32.0),
                      child: Text(
                        searchQuery.value.isNotEmpty
                            ? 'No messages matching "${searchQuery.value}".'
                            : simplified
                            ? 'No messages yet\nStart one with the button above when you are ready.'
                            : 'No conversations yet.\nTap the message icon above to start one.',
                        key: const Key('empty_messages_placeholder'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: simplified && searchQuery.value.isEmpty ? 20 : 12,
                          height: 1.35,
                          fontWeight: simplified && searchQuery.value.isEmpty
                              ? FontWeight.w600
                              : FontWeight.normal,
                          color: simplified && searchQuery.value.isEmpty
                              ? theme.colorScheme.onSurface
                              : Colors.grey.shade600,
                        ),
                      ),
                    ),
                  )
                : ListView.separated(
                    // The tab bar meets this list. Bottom space lets the last
                    // conversation scroll fully clear of it (#932).
                    padding: .fromLTRB(12, 4, 12, listBottomClearance),
                    itemCount: filteredThreads.length,
                    separatorBuilder: (_, _) => const Divider(height: 1, indent: 64),
                    itemBuilder: (context, index) {
                      final thread = filteredThreads[index];
                      return ListTile(
                        key: Key('thread-${thread.id}'),
                        contentPadding: const .symmetric(horizontal: 8, vertical: 4),
                        shape: RoundedRectangleBorder(borderRadius: .circular(8)),
                        leading: CircleAvatar(
                          backgroundColor: primary.withValues(alpha: 0.12),
                          foregroundColor: primary,
                          child: Text(
                            thread.avatarInitials,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                        ),
                        title: Column(
                          crossAxisAlignment: .start,
                          children: [
                            Text(
                              thread.participantName,
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (thread.messageType != null)
                                  Container(
                                    padding: const .symmetric(horizontal: 6, vertical: 1.5),
                                    decoration: BoxDecoration(
                                      color: Colors.grey.shade200,
                                      borderRadius: .circular(6),
                                    ),
                                    child: Text(
                                      thread.messageType!,
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.grey.shade700,
                                      ),
                                    ),
                                  ),
                                Text(
                                  thread.formattedDate(),
                                  key: Key('thread_date_${thread.id}'),
                                  style: TextStyle(fontSize: 10.5, color: Colors.grey.shade500),
                                ),
                                if (thread.unreadCount > 0)
                                  Container(
                                    padding: const .symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: primary,
                                      borderRadius: .circular(10),
                                    ),
                                    child: Text(
                                      '${thread.unreadCount}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                        subtitle: Padding(
                          padding: const .only(top: 2),
                          child: Text(
                            thread.subject != null
                                ? '${thread.subject}: ${thread.previewSnippet}'
                                : thread.previewSnippet,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: thread.unreadCount > 0
                                  ? theme.colorScheme.onSurface
                                  : theme.colorScheme.onSurfaceVariant,
                              fontWeight: thread.unreadCount > 0
                                  ? FontWeight.w500
                                  : FontWeight.normal,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        onTap: () {
                          final updated = thread.copyWith(unreadCount: 0) as T;
                          activeThread.value = updated;
                          threads.value = threads.value
                              .map((t) => t.id == thread.id ? updated : t)
                              .toList();
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
