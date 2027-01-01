import 'dart:async';

import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/presentation/async_action_button.dart';
import '../../../core/sync/powersync_upload_rejection.dart';
import '../../../core/presentation/system_insets.dart';
import '../../../core/presentation/unbroken_body_text.dart';
import '../../admin/data/admin_banning_repository.dart';
import '../../admin/domain/ban_standing.dart';
import '../../admin/presentation/account_paused_banner.dart';
import '../../auth/data/auth_repository.dart';
import '../../bema_weekly/bema_weekly_study.dart';
import '../../branding/presentation/brand_config_provider.dart';
import '../../profile/domain/member_profile.dart';
import '../data/comment_repository.dart';
import '../data/local_comment_repository.dart';
import '../domain/comment.dart';
import '../domain/post.dart';
import 'reaction_details_sheet.dart';
import 'reflections_providers.dart';
import 'tone_filter_row.dart';
import '../../auth/presentation/demo_read_only_notice.dart';

bool _isBemaContext(BuildContext context) {
  try {
    return ProviderScope.containerOf(context).read(communityBrandConfigProvider).isBema;
  } catch (_) {
    return false;
  }
}

/// Modal bottom sheet providing calm, threaded discussion replies under reflections.
class ThreadedDiscussionSheet extends HookConsumerWidget {
  final Post post;

  const ThreadedDiscussionSheet({super.key, required this.post});

  static Future<void> show(BuildContext context, {required Post post}) => showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (context) => SystemBottomInset(child: ThreadedDiscussionSheet(post: post)),
  );

  static const List<String> availableToneTags = [
    'None',
    '[Comfort Only]',
    '[Relatable]',
    '[Encouragement]',
    '[Prayer]',
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final commentsAsync = ref.watch(postCommentsStreamProvider(post.id));
    final currentProfile = ref.watch(memberProfileProvider);

    final replyingTo = useState<Comment?>(null);
    final selectedTone = useState<String>('None');
    final textController = useTextEditingController();
    useListenable(textController);
    final sendNotice = useState<String?>(null);
    final sendNoticePending = useState(false);
    final sendAttempt = useRef(0);
    final pendingSend = useRef<_PendingCommentSend?>(null);
    final isPaused = ref.watch(isCurrentMemberBannedProvider);

    final lastCommentText = useRef<String?>(null);
    final lastReplyTarget = useRef<Comment?>(null);
    final outstandingComments = useRef(<String, _OutstandingComment>{});

    useEffect(() {
      var cancelled = false;

      void handle(PowerSyncRejectedWrite write) {
        if (cancelled || write.table != 'belong_comments' || write.postId != post.id) return;
        if (!context.mounted) return;
        final owner = write.authorId?.trim() ?? '';
        if (owner.isNotEmpty && owner != currentProfile.userId) return;
        final outstanding = outstandingComments.value[write.id];
        if (outstanding == null) {
          if (outstandingComments.value.isNotEmpty) return;
          if (write.content.trim() != (lastCommentText.value ?? '')) {
            if (textController.text.trim().isNotEmpty) return;
          }
        }
        final draft = write.content.trim();
        final restored = restoreFailedCommentComposer(
          textController: textController,
          replyingTo: replyingTo,
          text: draft,
          replyTarget: outstanding?.replyTarget ?? lastReplyTarget.value,
        );
        sendNoticePending.value = false;
        if (!restored) {
          // Keep the rejection pending so the refused reply can be restored
          // after the member clears the new text.
          sendNotice.value = 'This reply was not saved. Your new words were left in place.';
          return;
        }
        pendingSend.value = null;
        outstandingComments.value = {
          for (final entry in outstandingComments.value.entries)
            if (entry.key != write.id) entry.key: entry.value,
        };
        powerSyncUploadRejectionBus.consume(write);
        sendNotice.value = 'This reply was not saved. Your words are still here.';
      }

      void schedule(PowerSyncRejectedWrite write) {
        WidgetsBinding.instance.addPostFrameCallback((_) => handle(write));
      }

      void retryPending() {
        if (textController.text.trim().isNotEmpty) return;
        for (final write in powerSyncUploadRejectionBus.pending) {
          handle(write);
        }
      }

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (cancelled) return;
        for (final write in powerSyncUploadRejectionBus.pending) {
          handle(write);
        }
      });
      textController.addListener(retryPending);
      final subscription = powerSyncUploadRejectionBus.events.listen(schedule);
      return () {
        cancelled = true;
        textController.removeListener(retryPending);
        subscription.cancel();
      };
    }, [post.id, textController]);

    useEffect(() {
      final repository = ref.read(commentRepositoryProvider);
      if (repository is! LocalCommentRepository) return null;
      final subscription = repository.commentWriteSettlements.listen((settlement) {
        final current = pendingSend.value;
        if (current == null || current.commentId != settlement.commentId) return;
        if (sendAttempt.value != current.attempt) return;
        pendingSend.value = null;
        if (!context.mounted) return;
        if (settlement.succeeded) {
          sendNoticePending.value = false;
          sendNotice.value = null;
          return;
        }
        final restored = restoreFailedCommentComposer(
          textController: textController,
          replyingTo: replyingTo,
          text: current.text,
          replyTarget: current.replyTarget,
        );
        sendNoticePending.value = false;
        sendNotice.value = commentSendFailedMessage(settlement.error!, restored: restored);
      });
      return () {
        subscription.cancel();
      };
    }, const []);
    final canSubmit = !isPaused && textController.text.trim().isNotEmpty;

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isBema = ref.watch(communityBrandConfigProvider).isBema;
    final weeklyStudy = isBema ? weeklyStudyForPost(post) : null;

    if (isPaused) {
      return const Material(child: Center(child: AccountPausedLockout()));
    }

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.90),
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        borderRadius: const .vertical(top: .circular(20)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Column(
        children: [
          // Drag handle
          Center(
            child: Container(
              margin: const .only(top: 10, bottom: 6),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: theme.dividerColor.withValues(alpha: 0.6),
                borderRadius: .circular(2),
              ),
            ),
          ),

          // Header
          Padding(
            padding: const .symmetric(horizontal: 16, vertical: 8),
            child: Row(
              mainAxisAlignment: .spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      const Text('💬', style: TextStyle(fontSize: 18)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Discussion & Replies',
                          key: const Key('threaded_discussion_sheet_title'),
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const Key('close_discussion_sheet_button'),
                  icon: const Icon(Icons.close),
                  tooltip: 'Close discussion',
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),

          // Original Post Context Banner
          Container(
            margin: const .symmetric(horizontal: 16, vertical: 4),
            padding: const .all(12),
            decoration: BoxDecoration(
              color: theme.cardColor.withValues(alpha: isDark ? 0.7 : 0.9),
              borderRadius: .circular(10),
              border: Border.all(color: theme.dividerColor.withValues(alpha: 0.5)),
            ),
            child: Row(
              crossAxisAlignment: .start,
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.15),
                  child: Text(
                    post.authorName.isNotEmpty ? post.authorName.characters.first : 'P',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              post.authorName,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Container(
                              padding: const .symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primary.withValues(alpha: 0.1),
                                borderRadius: .circular(4),
                              ),
                              child: Text(
                                toneTagLabel(post.toneTag, bema: isBema),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.bold,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      UnbrokenBodyText(
                        text: weeklyStudy == null
                            ? post.content
                            : weeklyDiscussionBody(weeklyStudy),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.textTheme.bodyMedium?.color?.withValues(alpha: 0.85),
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const Divider(height: 16),

          // Threaded Comments List
          Expanded(
            child: commentsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, stack) => Center(child: Text('Error loading comments: $err')),
              data: (comments) {
                if (comments.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const .all(24.0),
                      child: Column(
                        mainAxisSize: .min,
                        children: [
                          Icon(Icons.forum_outlined, size: 44, color: theme.disabledColor),
                          const SizedBox(height: 12),
                          Text(
                            'No replies yet',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Be the first to share an unhurried, gentle thought.',
                            key: const Key('empty_comments_placeholder'),
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12, color: theme.textTheme.bodySmall?.color),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return ListView.builder(
                  padding: const .symmetric(horizontal: 16, vertical: 8),
                  itemCount: comments.length,
                  itemBuilder: (context, index) {
                    final comment = comments[index];
                    return _CommentTile(
                      key: Key('comment_item_${comment.id}'),
                      comment: comment,
                      onReply: () => replyingTo.value = comment,
                      onReaction: (reaction) {
                        try {
                          final session = ref.read(authRepositoryProvider).currentSession();
                          ref
                              .read(commentRepositoryProvider)
                              .toggleReaction(
                                commentId: comment.id,
                                reactionType: reaction,
                                userId: session.userId,
                                displayName: session.displayName,
                                avatarUrl: session.photoUrl,
                              );
                        } catch (_) {
                          ref
                              .read(commentRepositoryProvider)
                              .addReaction(commentId: comment.id, reactionType: reaction);
                        }
                      },
                    );
                  },
                );
              },
            ),
          ),

          // Composer Area
          SafeArea(
            top: false,
            child: Padding(
              padding: .only(bottom: MediaQuery.of(context).viewInsets.bottom),
              child: Container(
                decoration: BoxDecoration(
                  color: theme.cardColor,
                  border: Border(top: BorderSide(color: theme.dividerColor.withValues(alpha: 0.5))),
                ),
                child: Column(
                  mainAxisSize: .min,
                  crossAxisAlignment: .stretch,
                  children: [
                    if (sendNotice.value != null)
                      Padding(
                        key: sendNoticePending.value
                            ? const Key('comment_send_pending_snackbar')
                            : const Key('comment_send_failed_snackbar'),
                        padding: const .fromLTRB(12, 8, 12, 0),
                        child: Text(
                          sendNotice.value!,
                          style: TextStyle(
                            fontSize: 12,
                            color: sendNoticePending.value
                                ? theme.colorScheme.onSurface
                                : theme.colorScheme.error,
                          ),
                        ),
                      ),

                    // Replying to banner
                    if (replyingTo.value != null)
                      Container(
                        padding: const .symmetric(horizontal: 16, vertical: 6),
                        color: theme.colorScheme.primary.withValues(alpha: 0.08),
                        child: Row(
                          children: [
                            const Icon(Icons.reply, size: 14),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Replying to @${replyingTo.value!.authorName}',
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                              ),
                            ),
                            IconButton(
                              key: const Key('cancel_reply_target_button'),
                              icon: const Icon(Icons.close, size: 14),
                              padding: .zero,
                              constraints: const BoxConstraints(),
                              tooltip: 'Cancel reply',
                              onPressed: () => replyingTo.value = null,
                            ),
                          ],
                        ),
                      ),

                    // Tone Tag Picker Row
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const .symmetric(horizontal: 12, vertical: 6),
                      child: Row(
                        children: availableToneTags.map((tag) {
                          final isSelected = selectedTone.value == tag;
                          return Padding(
                            padding: const .only(right: 6),
                            child: ChoiceChip(
                              label: Text(tag, style: const TextStyle(fontSize: 10)),
                              selected: isSelected,
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              onSelected: (val) {
                                if (val) selectedTone.value = tag;
                              },
                            ),
                          );
                        }).toList(),
                      ),
                    ),

                    // Input Field and Submit Button
                    Padding(
                      padding: const .fromLTRB(12, 0, 12, 8),
                      child: Row(
                        crossAxisAlignment: .end,
                        children: [
                          Expanded(
                            child: TextField(
                              key: const Key('comment_input_field'),
                              controller: textController,
                              maxLines: 4,
                              minLines: 1,
                              style: const TextStyle(fontSize: 13),
                              decoration: InputDecoration(
                                hintText: replyingTo.value != null
                                    ? 'Write a gentle reply to @${replyingTo.value!.authorName}...'
                                    : 'Share an unhurried, gentle thought...',
                                hintStyle: TextStyle(fontSize: 12, color: theme.hintColor),
                                contentPadding: const .symmetric(horizontal: 12, vertical: 10),
                                border: OutlineInputBorder(
                                  borderRadius: .circular(12),
                                  borderSide: BorderSide(color: theme.dividerColor),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: .circular(12),
                                  borderSide: BorderSide(
                                    color: theme.dividerColor.withValues(alpha: 0.6),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          // #977: AsyncActionButton ignores repeat taps and shows a
                          // spinner while the reply is saving.
                          AsyncActionButton(
                            key: const Key('submit_comment_button'),
                            variant: AsyncButtonVariant.filledIcon,
                            icon: const Icon(Icons.send, size: 18),
                            busyLabel: 'Sending reply',
                            tooltip: 'Submit reply',
                            onPressed: canSubmit
                                ? () async {
                                    final text = textController.text.trim();
                                    if (text.isEmpty) return;

                                    final attempt = ++sendAttempt.value;
                                    pendingSend.value = null;

                                    final author = currentProfile.displayName.isNotEmpty
                                        ? currentProfile.displayName
                                        : 'Fellowship Member';
                                    final replyTarget = replyingTo.value;

                                    lastCommentText.value = text;
                                    lastReplyTarget.value = replyTarget;
                                    final newComment = Comment(
                                      id: 'c_${DateTime.now().millisecondsSinceEpoch}',
                                      postId: post.id,
                                      parentCommentId: replyTarget?.id,
                                      authorName: author,
                                      content: text,
                                      toneTag: selectedTone.value == 'None'
                                          ? null
                                          : selectedTone.value,
                                      timestamp: DateTime.now(),
                                    );
                                    outstandingComments.value = {
                                      ...outstandingComments.value,
                                      newComment.id: _OutstandingComment(replyTarget: replyTarget),
                                    };

                                    // Clear right away so the reply doesn't look unsent
                                    // while the network write is still in flight.
                                    textController.clear();
                                    replyingTo.value = null;
                                    sendNotice.value = null;
                                    sendNoticePending.value = false;

                                    try {
                                      final created = await createContributionUnlessBanned(
                                        isBanned: ref.read(isCurrentMemberBannedProvider),
                                        create: () async {
                                          await ref
                                              .read(commentRepositoryProvider)
                                              .addComment(newComment);
                                        },
                                      );
                                      if (created && context.mounted) {
                                        showDemoReadOnlyNotice(context);
                                      }
                                      if (!created && context.mounted) {
                                        restoreFailedCommentComposer(
                                          textController: textController,
                                          replyingTo: replyingTo,
                                          text: text,
                                          replyTarget: replyTarget,
                                        );
                                      }
                                    } catch (error) {
                                      if (!context.mounted || sendAttempt.value != attempt) {
                                        return;
                                      }
                                      if (error is TimeoutException) {
                                        pendingSend.value = _PendingCommentSend(
                                          commentId: newComment.id,
                                          text: text,
                                          replyTarget: replyTarget,
                                          attempt: attempt,
                                        );
                                        sendNoticePending.value = true;
                                        sendNotice.value = commentSendPendingMessage;
                                      } else {
                                        final restored = restoreFailedCommentComposer(
                                          textController: textController,
                                          replyingTo: replyingTo,
                                          text: text,
                                          replyTarget: replyTarget,
                                        );
                                        sendNoticePending.value = false;
                                        sendNotice.value = commentSendFailedMessage(
                                          error,
                                          restored: restored,
                                        );
                                      }
                                    }
                                  }
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CommentTile extends StatelessWidget {
  final Comment comment;
  final VoidCallback onReply;
  final ValueChanged<String> onReaction;

  const _CommentTile({
    super.key,
    required this.comment,
    required this.onReply,
    required this.onReaction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isNested = comment.isNested;

    Widget content = Container(
      margin: const .symmetric(vertical: 4),
      padding: const .all(12),
      decoration: BoxDecoration(
        color: isNested ? theme.cardColor.withValues(alpha: 0.6) : theme.cardColor,
        borderRadius: .circular(10),
        border: Border.all(color: theme.dividerColor.withValues(alpha: isNested ? 0.3 : 0.6)),
      ),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          // Author & Tone Tag Row
          Row(
            mainAxisAlignment: .spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 11,
                      backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.12),
                      child: Text(
                        comment.authorName.isNotEmpty ? comment.authorName.characters.first : 'M',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        comment.authorName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ),
                    if (comment.toneTag != null) ...[
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          toneTagLabel(comment.toneTag!, bema: _isBemaContext(context)),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              // Flexible would take half the row. The time keeps its own width, capped.
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.3),
                child: Text(
                  _formatTimeAgo(comment.timestamp),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, color: theme.textTheme.bodySmall?.color),
                ),
              ),
            ],
          ),

          const SizedBox(height: 6),

          // Comment Content
          UnbrokenBodyText(
            text: comment.content,
            style: const TextStyle(fontSize: 12.5, height: 1.4),
          ),

          const SizedBox(height: 8),

          // Reactions & Reply Action
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _reactionButton(
                  context,
                  key: Key('comment_reaction_pray_${comment.id}'),
                  type: 'pray',
                  emoji: '🙏',
                  count: comment.countForReaction('pray'),
                  onTap: () => onReaction('pray'),
                ),
                const SizedBox(width: 6),
                _reactionButton(
                  context,
                  key: Key('comment_reaction_peace_${comment.id}'),
                  type: 'peace',
                  emoji: '🤍',
                  count: comment.countForReaction('peace'),
                  onTap: () => onReaction('peace'),
                ),
                if (comment.reactions.containsKey('encouraged') ||
                    comment.reactions.containsKey('relatable') ||
                    comment.reactionMembers.containsKey('encouraged') ||
                    comment.reactionMembers.containsKey('relatable')) ...[
                  const SizedBox(width: 6),
                  _reactionButton(
                    context,
                    key: Key('comment_reaction_encouraged_${comment.id}'),
                    type: 'encouraged',
                    emoji: '🌱',
                    count: comment.countForReaction('encouraged'),
                    onTap: () => onReaction('encouraged'),
                  ),
                  const SizedBox(width: 6),
                  _reactionButton(
                    context,
                    key: Key('comment_reaction_relatable_${comment.id}'),
                    type: 'relatable',
                    emoji: '😄',
                    count: comment.countForReaction('relatable'),
                    onTap: () => onReaction('relatable'),
                  ),
                ],
                const SizedBox(width: 12),
                TextButton.icon(
                  key: Key('reply_button_${comment.id}'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const .symmetric(horizontal: 6),
                  ),
                  icon: const Icon(Icons.reply, size: 13),
                  label: const Text('Reply', style: TextStyle(fontSize: 10.5)),
                  onPressed: onReply,
                ),
              ],
            ),
          ),
        ],
      ),
    );

    if (isNested) {
      return Padding(
        padding: const .only(left: 20),
        child: Row(
          crossAxisAlignment: .start,
          children: [
            Container(
              margin: const .only(top: 14, right: 8),
              width: 14,
              height: 14,
              alignment: Alignment.center,
              child: const Text('↳', style: TextStyle(fontSize: 13, color: Colors.blueGrey)),
            ),
            Expanded(child: content),
          ],
        ),
      );
    }

    return content;
  }

  Widget _reactionButton(
    BuildContext context, {
    required Key key,
    required String type,
    required String emoji,
    required int count,
    required VoidCallback onTap,
  }) => Tooltip(
    message: 'Tap to react • Long-press to see who reacted',
    child: InkWell(
      key: key,
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      onLongPress: () =>
          ReactionDetailsSheet.show(context, comment: comment, initialReactionType: type),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: Theme.of(context).dividerColor.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(emoji, style: const TextStyle(fontSize: 11)),
            if (count > 0) ...[
              const SizedBox(width: 4),
              Text('$count', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
            ],
          ],
        ),
      ),
    ),
  );

  String _formatTimeAgo(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }
}

/// Visible send failure for #978. Includes a Firestore error code when one is
/// present so a QA pass can record the real denial without opening a console.
///
/// Only says the words are still here when [restored] is true. If the member
/// has started a newer draft, the failed text is not in the composer (#981).
String commentSendFailedMessage(Object error, {bool restored = true}) {
  final suffix = restored ? ' Your words are still here.' : '';
  if (error is FirebaseException && error.code.isNotEmpty) {
    return 'This reply was not saved (${error.code}).$suffix';
  }
  return 'This reply was not saved.$suffix';
}

const commentSendPendingMessage = 'Still saving this reply.';

/// Put a failed reply back in the composer only when neither the text nor
/// the reply target has changed since the send (#981).
///
/// The two fields are restored together. If either one changed, both stay
/// as they are, so a newer draft is never paired with the old reply target.
/// Returns whether the failed reply was put back.
bool restoreFailedCommentComposer({
  required TextEditingController textController,
  required ValueNotifier<Comment?> replyingTo,
  required String text,
  required Comment? replyTarget,
}) {
  final textUnchanged = textController.text.isEmpty || textController.text == text;
  final target = replyingTo.value;
  final targetUnchanged = target == null || target == replyTarget;
  if (!textUnchanged || !targetUnchanged) return false;
  textController.text = text;
  replyingTo.value = replyTarget;
  return true;
}

class _OutstandingComment {
  const _OutstandingComment({required this.replyTarget});

  final Comment? replyTarget;
}

class _PendingCommentSend {
  const _PendingCommentSend({
    required this.commentId,
    required this.text,
    required this.replyTarget,
    required this.attempt,
  });

  final String commentId;
  final String text;
  final Comment? replyTarget;
  final int attempt;
}
