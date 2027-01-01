import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:refuge_drawing_canvas_ui/refuge_drawing_canvas_ui.dart';

import 'refuge_feedback_models.dart';

/// Callback notified whenever the form's unsaved draft or submission state changes.
typedef RefugeFeedbackDraftStateCallback = void Function({
  required bool hasUnsavedDraft,
  required bool isSubmitting,
});

/// Callback that opens the screenshot drawing dialog and returns PNG bytes.
typedef RefugeFeedbackDrawingLauncher = Future<Uint8List?> Function(
  BuildContext context,
  Uint8List? screenshotBytes,
);

/// Private member feedback form supporting 1-5 literal star ratings,
/// 3-intent sentiment cards, optional contact validation, drawing canvas
/// attachments via `refuge_drawing_canvas_ui`, and local submission receipts.
class RefugeFeedbackForm extends HookWidget {
  const RefugeFeedbackForm({
    super.key,
    required this.submissionSink,
    this.receiptStore,
    this.screenshotBytes,
    this.copy = const RefugeFeedbackCopy(),
    this.listPadding,
    this.onDraftStateChanged,
    this.onFormatError,
    this.onCaptureScreenshot,
    this.onOpenDrawingDialog,
  });

  final RefugeFeedbackSubmissionSink submissionSink;
  final RefugeFeedbackReceiptStore? receiptStore;
  final Uint8List? screenshotBytes;
  final RefugeFeedbackCopy copy;
  final EdgeInsets? listPadding;
  final RefugeFeedbackDraftStateCallback? onDraftStateChanged;
  final String Function(Object error)? onFormatError;
  final Future<Uint8List?> Function(BuildContext context)? onCaptureScreenshot;
  final RefugeFeedbackDrawingLauncher? onOpenDrawingDialog;

  @override
  Widget build(BuildContext context) {
    // TabBarView disposes offscreen pages. Keep this form mounted so a tab
    // switch cannot drop the draft, drawing, or in-flight submit state.
    useAutomaticKeepAlive();
    final selectedSentiment = useState<RefugeFeedbackSentiment>(RefugeFeedbackSentiment.happy);
    final selectedStarRating = useState<int>(5);
    final userChoseSentiment = useState(false);
    final userChoseStarRating = useState(false);
    final feedbackController = useTextEditingController();
    useListenable(feedbackController);
    final contactController = useTextEditingController();
    final contactError = useState<String?>(null);
    final drawingAttachment = useState<Uint8List?>(null);
    final isSubmitting = useState<bool>(false);
    final submittedMessage = useState<String?>(null);
    final feedbackScrollController = useScrollController();
    final localReceipts = useState<List<RefugeFeedbackReceipt>>([]);
    final currentSubmissionId = useRef<String?>(null);
    final activeReceiptStore = useMemoized(
      () => receiptStore ?? InMemoryRefugeFeedbackReceiptStore(),
      [receiptStore],
    );

    final notifyDraftState = useCallback(() {
      onDraftStateChanged?.call(
        hasUnsavedDraft:
            feedbackController.text.trim().isNotEmpty || drawingAttachment.value != null,
        isSubmitting: isSubmitting.value,
      );
    }, [feedbackController, drawingAttachment, isSubmitting, onDraftStateChanged]);

    useEffect(() {
      feedbackController.addListener(notifyDraftState);
      drawingAttachment.addListener(notifyDraftState);
      isSubmitting.addListener(notifyDraftState);
      return () {
        feedbackController.removeListener(notifyDraftState);
        drawingAttachment.removeListener(notifyDraftState);
        isSubmitting.removeListener(notifyDraftState);
      };
    }, [feedbackController, drawingAttachment, isSubmitting, notifyDraftState]);

    useEffect(() {
      var cancelled = false;
      unawaited(
        activeReceiptStore.loadReceipts().then((items) {
          if (!cancelled) {
            localReceipts.value = items;
          }
        }),
      );
      return () {
        cancelled = true;
      };
    }, [activeReceiptStore]);

    void publishFeedbackResult(String message) {
      submittedMessage.value = message;
      if (feedbackScrollController.hasClients) {
        feedbackScrollController.jumpTo(0);
      }
    }

    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final bottomInset = RefugeFeedbackSystemInsets.bottom(MediaQuery.of(context));
    final effectivePadding = listPadding ?? EdgeInsets.fromLTRB(16, 16, 16, 24 + bottomInset);

    return ListView(
      controller: feedbackScrollController,
      padding: effectivePadding,
      children: [
        if (submittedMessage.value != null) ...[
          _RefugeFeedbackResultBanner(message: submittedMessage.value!),
          const SizedBox(height: 12),
        ],
        Card(
          key: const Key('star_rating_bar'),
          elevation: 0,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: colorScheme.outlineVariant),
            borderRadius: .circular(12),
          ),
          color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
          margin: const .only(bottom: 12),
          child: Padding(
            padding: const .all(14),
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Row(
                  children: [
                    Icon(Icons.stars_rounded, color: colorScheme.primary, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        copy.starRatingTitle,
                        style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  copy.starRatingSubtitle,
                  style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: .spaceEvenly,
                  children: [
                    for (int star = 1; star <= 5; star++)
                      IconButton(
                        key: Key('star_rating_$star'),
                        tooltip: '',
                        onPressed: () {
                          unawaited(HapticFeedback.selectionClick());
                          selectedStarRating.value = star;
                          userChoseStarRating.value = true;
                          if (!userChoseSentiment.value) {
                            selectedSentiment.value = refugeFeedbackSentimentForStars(star);
                          }
                          submittedMessage.value = null;
                        },
                        iconSize: 32,
                        icon: Icon(
                          star <= selectedStarRating.value
                              ? Icons.star_rounded
                              : Icons.star_outline_rounded,
                          color: star <= selectedStarRating.value
                              ? Colors.amber.shade600
                              : colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Center(
                  child: Container(
                    key: const Key('star_rating_literal_label'),
                    padding: const .symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer.withValues(alpha: 0.6),
                      borderRadius: .circular(999),
                    ),
                    child: Text(
                      refugeFeedbackStarDescription(selectedStarRating.value),
                      style: textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        for (final sentiment in RefugeFeedbackSentiment.values)
          Card(
            key: Key('sentiment_${sentiment.name}'),
            elevation: 0,
            shape: RoundedRectangleBorder(
              side: BorderSide(
                color: selectedSentiment.value == sentiment
                    ? colorScheme.primary
                    : colorScheme.outlineVariant,
                width: selectedSentiment.value == sentiment ? 2.0 : 1.0,
              ),
              borderRadius: .circular(12),
            ),
            margin: const .only(bottom: 10),
            color: selectedSentiment.value == sentiment
                ? colorScheme.primaryContainer.withValues(alpha: 0.3)
                : null,
            child: InkWell(
              borderRadius: .circular(12),
              onTap: () {
                selectedSentiment.value = sentiment;
                userChoseSentiment.value = true;
                if (!userChoseStarRating.value) {
                  selectedStarRating.value = switch (sentiment) {
                    RefugeFeedbackSentiment.happy => 5,
                    RefugeFeedbackSentiment.neutral => 3,
                    RefugeFeedbackSentiment.sad => 1,
                  };
                }
                feedbackController.clear();
                submittedMessage.value = null;
              },
              child: Padding(
                padding: const .all(12),
                child: Row(
                  children: [
                    Text(sentiment.emoji, style: const TextStyle(fontSize: 24)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: .start,
                        children: [
                          Text(
                            sentiment.label,
                            style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            sentiment.subtitle,
                            style: textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (selectedSentiment.value == sentiment)
                      Icon(Icons.check_circle, color: colorScheme.primary),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 12),
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: colorScheme.outlineVariant),
            borderRadius: .circular(12),
          ),
          child: Padding(
            padding: const .all(14),
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(
                  copy.promptTitleFor(selectedSentiment.value),
                  style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('feedback_message_input'),
                  controller: feedbackController,
                  maxLines: 4,
                  decoration: InputDecoration(
                    hintText: selectedSentiment.value.promptHint,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('feedback_contact_input'),
                  controller: contactController,
                  onChanged: (value) {
                    contactError.value = RefugeFeedbackContactValidator.errorText(value);
                  },
                  decoration: InputDecoration(
                    labelText: copy.contactLabel,
                    errorText: contactError.value,
                    errorMaxLines: 3,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                if (drawingAttachment.value != null) ...[
                  Container(
                    key: const Key('attached_scribble_preview_container'),
                    padding: const .all(8),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                      borderRadius: .circular(10),
                      border: Border.all(color: colorScheme.outlineVariant),
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: .circular(6),
                          child: Image.memory(
                            drawingAttachment.value!,
                            key: const Key('attached_scribble_thumbnail'),
                            width: 60,
                            height: 40,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: .start,
                            mainAxisSize: .min,
                            children: [
                              Text(
                                copy.scribblePreviewTitle,
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                              ),
                              Text(
                                '${drawingAttachment.value!.lengthInBytes ~/ 1024} KB kept with this note (not uploaded)',
                                style: TextStyle(fontSize: 10, color: colorScheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          key: const Key('remove_scribble_attachment_button'),
                          tooltip: copy.scribbleRemoveTooltip,
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => drawingAttachment.value = null,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ] else ...[
                  OutlinedButton.icon(
                    key: const Key('open_feedback_drawing_button'),
                    onPressed: () async {
                      final capture = onCaptureScreenshot ?? captureEnclosingScreenshot;
                      final live = await capture(context);
                      final screenshot = live ?? screenshotBytes;
                      if (!context.mounted) return;
                      final launcher =
                          onOpenDrawingDialog ??
                          (ctx, bytes) => FeedbackDrawingDialog.show(
                            ctx,
                            screenshotBytes: bytes,
                            copy: copy.drawingCanvasCopy,
                          );
                      final result = await launcher(context, screenshot);
                      if (result != null && result.isNotEmpty && context.mounted) {
                        drawingAttachment.value = result;
                      }
                    },
                    icon: const Icon(Icons.draw_outlined, size: 18),
                    label: Text(copy.drawButtonLabel, style: const TextStyle(fontSize: 12)),
                  ),
                  const SizedBox(height: 12),
                ],
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      key: const Key('submit_feedback_button'),
                      onPressed: isSubmitting.value
                          ? null
                          : () async {
                              final text = feedbackController.text.trim();
                              final contact = contactController.text.trim();
                              final contactProblem = RefugeFeedbackContactValidator.errorText(
                                contact,
                              );
                              contactError.value = contactProblem;
                              if (text.isEmpty) {
                                publishFeedbackResult(copy.emptyMessagePrompt);
                                return;
                              }
                              if (contactProblem != null) {
                                submittedMessage.value = null;
                                return;
                              }
                              isSubmitting.value = true;
                              try {
                                currentSubmissionId.value ??=
                                    'feedback_${DateTime.now().millisecondsSinceEpoch}';
                                final sentiment = selectedSentiment.value;
                                final attachmentBytes = drawingAttachment.value;
                                final result = await submissionSink.submit(
                                  RefugeFeedbackSubmissionRequest(
                                    sentiment: sentiment,
                                    message: text,
                                    rating: selectedStarRating.value,
                                    contact: contact.isNotEmpty ? contact : null,
                                    drawingAttachment: attachmentBytes,
                                    submissionId: currentSubmissionId.value!,
                                  ),
                                );
                                if (!context.mounted) return;

                                final confirmation =
                                    result.confirmationMessage ??
                                    _defaultConfirmationMessage(
                                      sentiment: sentiment,
                                      result: result,
                                      contact: contact,
                                      copy: copy,
                                    );
                                publishFeedbackResult(confirmation);

                                final receipt = RefugeFeedbackReceipt(
                                  id: DateTime.now().millisecondsSinceEpoch.toString(),
                                  message: text,
                                  sentimentLabel: sentiment.label,
                                  sentimentEmoji: sentiment.emoji,
                                  rating: selectedStarRating.value,
                                  contact: contact.isNotEmpty ? contact : null,
                                  hasDrawing: result.keptDrawing || result.hasHostedAttachment,
                                  timestamp: DateTime.now(),
                                );
                                await activeReceiptStore.saveReceipt(receipt);
                                if (!context.mounted) return;
                                localReceipts.value = [receipt, ...localReceipts.value];

                                feedbackController.clear();
                                drawingAttachment.value = null;
                                currentSubmissionId.value = null;
                              } on Exception catch (e) {
                                if (!context.mounted) return;
                                publishFeedbackResult(
                                  onFormatError?.call(e) ??
                                      'Could not submit feedback: $e. '
                                          'Your note and drawing are safely preserved so you can retry.',
                                );
                              } finally {
                                if (context.mounted) {
                                  isSubmitting.value = false;
                                }
                              }
                            },
                      icon: isSubmitting.value
                          ? const Icon(Icons.hourglass_empty_rounded, size: 18)
                          : const Icon(Icons.send_rounded, size: 18),
                      label: Text(
                        selectedSentiment.value.isPrivateTriage
                            ? copy.sendPrivateLabel
                            : copy.sendPraiseLabel,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (localReceipts.value.isNotEmpty) ...[
          const SizedBox(height: 14),
          _RefugeRecentSubmissionsHistoryCard(
            receipts: localReceipts.value,
            subtitle: copy.recentSubmissionsSubtitle,
            colorScheme: colorScheme,
            textTheme: textTheme,
          ),
        ],
      ],
    );
  }

  static String _defaultConfirmationMessage({
    required RefugeFeedbackSentiment sentiment,
    required RefugeFeedbackSubmissionResult result,
    required String contact,
    required RefugeFeedbackCopy copy,
  }) {
    if (sentiment.isPrivateTriage || result.externalReferenceNumber != null) {
      return refugeFeedbackSavedForOrganizers(
        hasReplyEmail: RefugeFeedbackContactValidator.looksLikeEmail(contact),
        keptDrawing: result.keptDrawing,
      );
    }
    return result.keptDrawing
        ? '${copy.praiseSavedMessage} Your drawing is saved with the note.'
        : copy.praiseSavedMessage;
  }
}

class _RefugeRecentSubmissionsHistoryCard extends StatelessWidget {
  const _RefugeRecentSubmissionsHistoryCard({
    required this.receipts,
    required this.subtitle,
    required this.colorScheme,
    required this.textTheme,
  });

  final List<RefugeFeedbackReceipt> receipts;
  final String subtitle;
  final ColorScheme colorScheme;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) => Card(
    key: const Key('recent_submissions_history_card'),
    elevation: 0,
    shape: RoundedRectangleBorder(
      side: BorderSide(color: colorScheme.outlineVariant),
      borderRadius: .circular(12),
    ),
    child: ExpansionTile(
      key: const Key('recent_submissions_expansion_tile'),
      initiallyExpanded: true,
      tilePadding: const .symmetric(horizontal: 14, vertical: 2),
      childrenPadding: const .fromLTRB(14, 0, 14, 14),
      leading: Icon(Icons.history_rounded, color: colorScheme.primary, size: 20),
      title: Text(
        'Your Recent Submissions (${receipts.length})',
        style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
      ),
      subtitle: Text(
        subtitle,
        style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
      ),
      children: receipts.map((r) {
        final timeStr =
            '${r.timestamp.month}/${r.timestamp.day} at '
            '${r.timestamp.hour.toString().padLeft(2, '0')}:'
            '${r.timestamp.minute.toString().padLeft(2, '0')}';
        return Container(
          key: Key('feedback_receipt_${r.id}'),
          margin: const .only(top: 8),
          padding: const .all(10),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
            borderRadius: .circular(8),
            border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
          ),
          child: Column(
            crossAxisAlignment: .start,
            children: [
              Row(
                mainAxisAlignment: .spaceBetween,
                children: [
                  Flexible(
                    child: Row(
                      mainAxisSize: .min,
                      children: [
                        Text(r.sentimentEmoji, style: const TextStyle(fontSize: 14)),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            r.sentimentLabel,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                        ),
                        if (r.rating != null) ...[
                          const SizedBox(width: 6),
                          Text(
                            '${r.rating}★',
                            style: const TextStyle(fontSize: 11, color: Colors.amber),
                          ),
                        ],
                        if (r.hasDrawing) ...[
                          const SizedBox(width: 6),
                          const Icon(Icons.draw_outlined, size: 13),
                        ],
                      ],
                    ),
                  ),
                  Text(
                    timeStr,
                    style: textTheme.bodySmall?.copyWith(
                      fontSize: 10,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(r.message, style: textTheme.bodySmall?.copyWith(fontSize: 12)),
              if (r.contact != null && r.contact!.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  'Contact: ${r.contact}',
                  style: textTheme.bodySmall?.copyWith(
                    fontSize: 10,
                    fontStyle: FontStyle.italic,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        );
      }).toList(),
    ),
  );
}

class _RefugeFeedbackResultBanner extends StatelessWidget {
  const _RefugeFeedbackResultBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      key: const Key('feedback_success_banner'),
      padding: const .all(10),
      decoration: BoxDecoration(color: colorScheme.primaryContainer, borderRadius: .circular(8)),
      child: Semantics(
        identifier: 'feedback_submit_result',
        label: message,
        container: true,
        child: Text(
          message,
          style: textTheme.bodySmall?.copyWith(
            color: colorScheme.onPrimaryContainer,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
