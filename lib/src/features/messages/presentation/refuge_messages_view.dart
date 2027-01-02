import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_messages_ui/refuge_messages_ui.dart';

import '../../../core/config/app_flavor.dart';
import '../../branding/presentation/brand_config_provider.dart';
import '../../../core/presentation/system_insets.dart';
import '../../notifications/presentation/notifications_controller.dart';
import '../data/direct_message_mailbox.dart';
import '../data/direct_message_providers.dart';
import '../data/powersync_direct_message_store.dart';
import '../domain/message_recipient.dart';
import '../domain/message_thread.dart';

/// Direct Messages View featuring calm, asynchronous communication (Issue #288, #330, #818).
/// Supports message searching, thread list with avatars, dates, subjects,
/// and "Who's Here" compose modal with multi-recipient selection and named groups.
class RefugeMessagesView extends HookConsumerWidget {
  const RefugeMessagesView({
    super.key,
    this.initialThreads,
    this.onBackToHome,
    this.initialActiveThreadId,
    this.initialComposeRecipients,
  });

  final List<MessageThread>? initialThreads;
  final VoidCallback? onBackToHome;
  final String? initialActiveThreadId;
  final List<MessageRecipient>? initialComposeRecipients;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flavor = ref.watch(appFlavorProvider);
    final brand = ref.watch(communityBrandConfigProvider);
    final includeSamples = ref.watch(messageRecipientIncludeSamplesProvider);
    final allowSamples = allowBelongSampleRecipients(
      includeSamples: includeSamples,
      isProduction: flavor.isProduction,
      bema: brand.isBema,
    );

    final baseThreads =
        initialThreads ?? (allowSamples ? MessageThread.sampleThreads() : const <MessageThread>[]);
    final threads = useState<List<MessageThread>>(baseThreads);
    final mailbox = ref.watch(directMessageMailboxProvider);
    final openedInitialCompose = useState(false);

    fb_auth.User? currentUser() {
      try {
        if (Firebase.apps.isEmpty) return null;
        return fb_auth.FirebaseAuth.instance.currentUser;
      } catch (_) {
        return null;
      }
    }

    useEffect(() {
      if (initialThreads != null) return null;
      final user = currentUser();
      if (user == null) {
        if (!allowSamples) {
          threads.value = const <MessageThread>[];
        }
        // A demo session has no Firebase user but still owns stored replies.
        var cancelledDemo = false;
        Future.microtask(() async {
          final restored = await withStoredSampleReplies(threads.value);
          if (!cancelledDemo) threads.value = restored;
        });
        return () {
          cancelledDemo = true;
        };
      }
      var cancelled = false;
      Future.microtask(() async {
        final remote = await mailbox.loadThreads(user.uid);
        if (cancelled) return;
        if (remote.isNotEmpty) {
          threads.value = remote;
        } else if (!allowSamples) {
          threads.value = const <MessageThread>[];
        }
        final restored = await withStoredSampleReplies(threads.value);
        if (!cancelled) threads.value = restored;
      });
      return () {
        cancelled = true;
      };
    }, [mailbox, allowSamples]);

    useEffect(() {
      final user = currentUser();
      if (user == null) return null;
      Future.microtask(() async {
        await ref
            .read(refugeNotificationsProvider.notifier)
            .syncDirectMessageNotifications(mailbox, user.uid);
      });
      return null;
    }, [mailbox]);
    final activeThread = useState<MessageThread?>(
      eligibleThreadForBrand(threads: baseThreads, id: initialActiveThreadId, bema: brand.isBema),
    );

    useEffect(() {
      if (initialActiveThreadId != null) {
        final matching = eligibleThreadForBrand(
          threads: threads.value,
          id: initialActiveThreadId,
          bema: brand.isBema,
        );
        if (matching != null) {
          activeThread.value = matching;
        }
      }
      return null;
    }, [initialActiveThreadId, brand.isBema]);

    useEffect(() {
      final current = activeThread.value;
      if (current == null) return null;
      if (eligibleThreadForBrand(threads: threads.value, id: current.id, bema: brand.isBema) ==
          null) {
        activeThread.value = null;
      }
      return null;
    }, [threads.value, brand.isBema]);
    Future<void> persistReply(MessageThread current, String text) async {
      if (current.isSample) {
        // Sample threads are never delivered, but the reply is kept in local
        // direct_messages so it is still there after reload (#1344).
        final sent = activeThread.value!.messages.last;
        await saveSampleThreadReply(
          threadId: current.id,
          messageId: sent.id,
          body: text,
          sentAt: sent.sentAt,
        );
        return;
      }

      final user = currentUser();
      final senderId = user?.uid ?? 'guest-local';
      final senderName = user?.displayName?.trim().isNotEmpty == true
          ? user!.displayName!.trim()
          : 'Fellow Member';
      final targetIds = current.recipientIds.isNotEmpty
          ? current.recipientIds
          : current.participantIds.where((id) => id != senderId).toList();
      final recipients = <MessageRecipient>[];
      for (var i = 0; i < targetIds.length; i++) {
        final name = i < current.recipientNames.length
            ? current.recipientNames[i]
            : current.participantName;
        recipients.add(MessageRecipient(id: targetIds[i], name: name, tagline: ''));
      }
      if (recipients.isEmpty) {
        recipients.add(
          MessageRecipient(id: current.id, name: current.participantName, tagline: ''),
        );
      }

      final result = await mailbox.sendMessage(
        senderId: senderId,
        senderName: senderName,
        recipients: recipients,
        content: text,
        subject: current.subject,
        groupName: current.groupName,
        existingThreadId: current.id,
        existingMessages: current.messages,
      );
      if (result.outcome == DirectMessageSendOutcome.deviceOnly &&
          flavor.isProduction &&
          context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Reply stayed on this device only. Check your connection.')),
        );
      }
    }

    void openNewMessageModal([List<MessageRecipient>? preselected]) {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => SystemBottomInset(
          child: Consumer(
            builder: (_, sheetRef, _) {
              final directory =
                  sheetRef.watch(messageRecipientDirectoryProvider).valueOrNull ??
                  const <MessageRecipient>[];
              return RefugeNewMessageSheet(
                directory: directory.map(_pickerRow).toList(),
                initialRecipients: (preselected ?? const []).map(_pickerRow).toList(),
                onSendMessage: (picked, subject, content, groupName) async {
                  final recipients = [
                    for (final p in picked)
                      [...directory, ...?preselected].firstWhere((r) => r.id == p.id),
                  ];
                  final user = currentUser();
                  final senderId = user?.uid ?? 'guest-local';
                  final senderName = user?.displayName?.trim().isNotEmpty == true
                      ? user!.displayName!.trim()
                      : 'Fellow Member';
                  final result = await mailbox.sendMessage(
                    senderId: senderId,
                    senderName: senderName,
                    recipients: recipients,
                    content: content,
                    subject: subject.trim().isEmpty ? null : subject.trim(),
                    groupName: groupName,
                  );
                  final updated = [
                    result.thread,
                    ...threads.value.where((t) => t.id != result.thread.id),
                  ];
                  threads.value = updated;
                  activeThread.value = result.thread;
                  if (user != null && result.outcome == DirectMessageSendOutcome.delivered) {
                    if (!context.mounted) return RefugeMessageSendOutcome.delivered;
                    await ref
                        .read(refugeNotificationsProvider.notifier)
                        .syncDirectMessageNotifications(mailbox, user.uid);
                  }
                  return RefugeMessageSendOutcome.values.byName(result.outcome.name);
                },
              );
            },
          ),
        ),
      );
    }

    useEffect(() {
      final initial = initialComposeRecipients;
      if (initial != null && initial.isNotEmpty && !openedInitialCompose.value) {
        openedInitialCompose.value = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) {
            openNewMessageModal(initial);
          }
        });
      }
      return null;
    }, [initialComposeRecipients]);

    return RefugeMessagesInbox<MessageThread>(
      threads: threads,
      activeThread: activeThread,
      isVisible: brand.isBema ? (thread) => !isBelongSeedThread(thread) : null,
      simplified: brand.isBema,
      onBackToHome: onBackToHome,
      onNewMessage: openNewMessageModal,
      onReplySent: persistReply,
      // The tab bar meets the list; this clears the system navigation bar (#932).
      listBottomClearance: 24 + SystemInsets.navigationBar(MediaQuery.of(context)),
    );
  }
}

RefugeMessageRecipient _pickerRow(MessageRecipient member) => RefugeMessageRecipient(
  id: member.id,
  name: member.name,
  initials: member.initials,
  subtitle: member.pickerSubtitle,
  matches: member.matchesQuery,
  isSample: member.isSample,
);
