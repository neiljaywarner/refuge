import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:refuge_drawing_canvas_ui/refuge_drawing_canvas_ui.dart';

import 'refuge_feedback_form.dart';
import 'refuge_feedback_models.dart';

/// Optional leading tab shown alongside [RefugeFeedbackForm] inside
/// [RefugeFeedbackSheet] (for example, a community roadmap voting board).
@immutable
class const RefugeFeedbackLeadingTab({
  required final String label,
  required final Key tabKey,
  required final String webIdentifier,
  required final WidgetBuilder builder,
});

/// Modal sheet shell hosting [RefugeFeedbackForm] with safe-area bottom insets,
/// large-text header scrolling, unsaved-draft discard confirmation, and an
/// optional leading tab.
class RefugeFeedbackSheet extends HookWidget {
  const RefugeFeedbackSheet({
    super.key,
    required this.submissionSink,
    this.receiptStore,
    this.screenshotBytes,
    this.copy = const RefugeFeedbackCopy(),
    this.headerIcon = Icons.feedback_outlined,
    this.leadingTab,
    this.feedbackTabLabel = 'Share Feedback',
    this.initialTabIndex = 0,
    this.onFormatError,
    this.onCaptureScreenshot,
    this.onOpenDrawingDialog,
  });

  final RefugeFeedbackSubmissionSink submissionSink;
  final RefugeFeedbackReceiptStore? receiptStore;
  final Uint8List? screenshotBytes;
  final RefugeFeedbackCopy copy;
  final IconData headerIcon;
  final RefugeFeedbackLeadingTab? leadingTab;
  final String feedbackTabLabel;
  final int initialTabIndex;
  final String Function(Object error)? onFormatError;
  final Future<Uint8List?> Function(BuildContext context)? onCaptureScreenshot;
  final RefugeFeedbackDrawingLauncher? onOpenDrawingDialog;

  /// Opens [RefugeFeedbackSheet] as a modal bottom sheet wrapped in
  /// [RefugeFeedbackBottomInset] and [feedbackSheetRepaintBoundaryKey].
  static Future<void> show(
    BuildContext context, {
    required RefugeFeedbackSubmissionSink submissionSink,
    RefugeFeedbackReceiptStore? receiptStore,
    Uint8List? screenshotBytes,
    RefugeFeedbackCopy copy = const RefugeFeedbackCopy(),
    IconData headerIcon = Icons.feedback_outlined,
    RefugeFeedbackLeadingTab? leadingTab,
    String feedbackTabLabel = 'Share Feedback',
    int initialTabIndex = 0,
    String Function(Object error)? onFormatError,
    Future<Uint8List?> Function(BuildContext context)? onCaptureScreenshot,
    RefugeFeedbackDrawingLauncher? onOpenDrawingDialog,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => RefugeFeedbackBottomInset(
      child: FractionallySizedBox(
        heightFactor: 0.88,
        child: RepaintBoundary(
          key: feedbackSheetRepaintBoundaryKey,
          child: RefugeFeedbackSheet(
            submissionSink: submissionSink,
            receiptStore: receiptStore,
            screenshotBytes: screenshotBytes,
            copy: copy,
            headerIcon: headerIcon,
            leadingTab: leadingTab,
            feedbackTabLabel: feedbackTabLabel,
            initialTabIndex: initialTabIndex,
            onFormatError: onFormatError,
            onCaptureScreenshot: onCaptureScreenshot,
            onOpenDrawingDialog: onOpenDrawingDialog,
          ),
        ),
      ),
    ),
  );

  /// Displays a friendly dialog confirming whether the member wants to discard
  /// unsaved feedback text or drawing strokes.
  static Future<bool> confirmDiscardDraft(
    BuildContext context, {
    RefugeFeedbackCopy copy = const RefugeFeedbackCopy(),
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colorScheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          key: const Key('confirm_discard_feedback_dialog'),
          title: Text(copy.discardDialogTitle),
          content: Text(copy.discardDialogBody),
          actions: [
            TextButton(
              key: const Key('discard_feedback_cancel_button'),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(copy.discardKeepEditingLabel),
            ),
            FilledButton(
              key: const Key('discard_feedback_confirm_button'),
              style: FilledButton.styleFrom(
                backgroundColor: colorScheme.error,
                foregroundColor: colorScheme.onError,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(copy.discardConfirmLabel),
            ),
          ],
        );
      },
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final hasTabs = leadingTab != null;
    final clampedIndex = hasTabs ? initialTabIndex.clamp(0, 1) : 0;
    final vsync = useSingleTickerProvider();
    final tabController = useMemoized(
      () => TabController(length: hasTabs ? 2 : 1, initialIndex: clampedIndex, vsync: vsync),
      [hasTabs, clampedIndex, vsync],
    );
    useEffect(() => tabController.dispose, [tabController]);
    final draftState = useState(false);
    final submittingState = useState(false);

    final handleDraftStateChanged = useCallback(({
      required bool hasUnsavedDraft,
      required bool isSubmitting,
    }) {
      draftState.value = hasUnsavedDraft;
      submittingState.value = isSubmitting;
    }, const []);

    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final bottomInset = RefugeFeedbackSystemInsets.bottom(MediaQuery.of(context));
    final listPadding = EdgeInsets.fromLTRB(16, 16, 16, 24 + bottomInset);
    final isLargeText = MediaQuery.textScalerOf(context).scale(1) > _largeTextScaleThreshold;

    final feedbackForm = RefugeFeedbackForm(
      submissionSink: submissionSink,
      receiptStore: receiptStore,
      screenshotBytes: screenshotBytes,
      copy: copy,
      listPadding: listPadding,
      onDraftStateChanged: handleDraftStateChanged,
      onFormatError: onFormatError,
      onCaptureScreenshot: onCaptureScreenshot,
      onOpenDrawingDialog: onOpenDrawingDialog,
    );

    return PopScope(
      canPop: !draftState.value && !submittingState.value,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (submittingState.value) return;
        final shouldDiscard = await confirmDiscardDraft(context, copy: copy);
        if (shouldDiscard && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Column(
        children: [
          _RefugeFeedbackSheetHeader(
            isLargeText: isLargeText,
            maxHeight: MediaQuery.sizeOf(context).height * 0.34,
            child: Column(
              mainAxisSize: .min,
              children: [
                Padding(
                  padding: const .fromLTRB(20, 4, 20, 8),
                  child: Row(
                    children: [
                      Icon(headerIcon, color: colorScheme.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: .start,
                          children: [
                            Text(
                              copy.sheetTitle,
                              style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                            ),
                            Text(
                              copy.sheetSubtitle,
                              style: textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        key: const Key('close_feedback_sheet_button'),
                        tooltip: copy.closeTooltip,
                        onPressed: () async {
                          if (submittingState.value) return;
                          if (draftState.value) {
                            final shouldDiscard = await confirmDiscardDraft(context, copy: copy);
                            if (shouldDiscard && context.mounted) {
                              Navigator.of(context).pop();
                            }
                          } else {
                            Navigator.of(context).pop();
                          }
                        },
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                if (leadingTab case final leading?)
                  TabBar(
                    controller: tabController,
                    isScrollable: isLargeText,
                    tabAlignment: isLargeText ? .start : .fill,
                    tabs: [
                      Tab(
                        key: leading.tabKey,
                        child: _webLabeledButton(
                          label: leading.label,
                          identifier: leading.webIdentifier,
                          onTap: () => tabController.animateTo(0),
                          child: Text(leading.label),
                        ),
                      ),
                      Tab(
                        key: const Key('tab_private_feedback'),
                        child: _webLabeledButton(
                          label: feedbackTabLabel,
                          identifier: 'tab_share_feedback',
                          onTap: () => tabController.animateTo(1),
                          child: Text(feedbackTabLabel),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          Expanded(
            child: leadingTab != null
                ? TabBarView(
                    controller: tabController,
                    children: [
                      _KeepAliveTab(child: leadingTab!.builder(context)),
                      _KeepAliveTab(child: feedbackForm),
                    ],
                  )
                : feedbackForm,
          ),
        ],
      ),
    );
  }
}

/// Keeps a [TabBarView] page mounted so switching tabs does not dispose it.
class _KeepAliveTab extends HookWidget {
  const _KeepAliveTab({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    useAutomaticKeepAlive();
    return child;
  }
}

/// Text scale above which the feedback header scrolls and the tabs stop sharing
/// the width. The header and the tabs both use this cutoff.
const double _largeTextScaleThreshold = 1.15;

/// Scrolls the feedback title and tabs only when system text is large.
class _RefugeFeedbackSheetHeader extends StatelessWidget {
  const _RefugeFeedbackSheetHeader({
    required this.isLargeText,
    required this.maxHeight,
    required this.child,
  });

  final bool isLargeText;
  final double maxHeight;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!isLargeText) return child;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SingleChildScrollView(child: child),
    );
  }
}

/// Web automation drops some button labels. This node keeps [label] as the
/// accessible name and [identifier] as the resource id. Mobile is unchanged.
Widget _webLabeledButton({
  required String label,
  required String identifier,
  required VoidCallback onTap,
  required Widget child,
}) {
  if (!kIsWeb) return child;
  return Semantics(
    label: label,
    identifier: identifier,
    button: true,
    container: true,
    excludeSemantics: true,
    onTap: onTap,
    child: child,
  );
}
