import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:refuge_drawing_canvas_ui/refuge_drawing_canvas_ui.dart';

/// Literal, neurodivergent-affirming feedback categories ("Private Feedback,
/// Public Praise") designed to eliminate the ambiguity of 1-5 star ratings.
enum RefugeFeedbackSentiment {
  /// Praise: Celebrates what feels calm, welcoming, or helpful.
  happy(
    emoji: '💚',
    label: 'Works Great',
    subtitle: 'Public Praise',
    promptTitle: 'What feels calm, clear, or welcoming?',
    promptHint: 'Share what you love so our organizers know which features and spaces to protect!',
    isPrivateTriage: false,
  ),

  /// Idea / Suggestion: Literal, private constructive improvement or sensory tweak.
  neutral(
    emoji: '💡',
    label: 'Idea / Tweak',
    subtitle: 'Private Suggestion',
    promptTitle: 'What would make this space clearer or calmer for you?',
    promptHint: 'Suggest a feature, a clearer label, or a sensory improvement. Routed directly to our private organizer triage queue.',
    isPrivateTriage: true,
  ),

  /// Bug / Sensory Overload: Direct, judgment-free private triage.
  sad(
    emoji: '🛠️',
    label: 'Bug / Confusing',
    subtitle: 'Private Triage',
    promptTitle: 'What felt broken, confusing, or overwhelming?',
    promptHint: 'Tell us what happened — this goes straight to our private organizer & engineering triage queue.',
    isPrivateTriage: true,
  );

  const RefugeFeedbackSentiment({
    required this.emoji,
    required this.label,
    required this.subtitle,
    required this.promptTitle,
    required this.promptHint,
    required this.isPrivateTriage,
  });

  final String emoji;
  final String label;
  final String subtitle;
  final String promptTitle;
  final String promptHint;
  final bool isPrivateTriage;
}

/// Literal description for a 1-5 star rating pick.
String refugeFeedbackStarDescription(int stars) => switch (stars) {
  5 => '5 ★ · Love it! Works great',
  4 => '4 ★ · Good experience',
  3 => "3 ★ · It's okay, could be better",
  2 => '2 ★ · Frustrating / Needs work',
  _ => '1 ★ · Broken / Very confusing',
};

/// Default sentiment derived from a 1-5 star rating pick.
RefugeFeedbackSentiment refugeFeedbackSentimentForStars(int stars) {
  if (stars >= 4) return RefugeFeedbackSentiment.happy;
  if (stars == 3) return RefugeFeedbackSentiment.neutral;
  return RefugeFeedbackSentiment.sad;
}

/// Member-facing confirmation after a note is saved for organizers.
///
/// Issue trackers and clipboard handoff stay out of this sentence.
String refugeFeedbackSavedForOrganizers({required bool hasReplyEmail, required bool keptDrawing}) {
  final reply = hasReplyEmail ? '' : ' We can only reply if you add a valid email.';
  final drawing = keptDrawing ? ' Your drawing is saved with the note.' : '';
  return 'Thanks! Your note was saved for organizers.$reply$drawing';
}

/// Checks the optional "name or email" field on the feedback sheet.
///
/// Empty text is allowed. A name with no `@` is allowed. A value that
/// contains `@` must be one full address so organizers can reply.
abstract final class RefugeFeedbackContactValidator {
  /// Shown under the field when a value contains `@` but is not an address.
  static const emailError =
      "That doesn't look like an email. Use a name, or a full address like name@example.com.";

  static final _emailPattern = RegExp(r'^[a-zA-Z0-9_.+-]+@[a-zA-Z0-9-]+\.[a-zA-Z0-9-.]+$');

  /// Inline error for [raw], or null when the contact may be submitted.
  static String? errorText(String raw) {
    final contact = raw.trim();
    if (contact.isEmpty || !contact.contains('@')) return null;
    if (_emailPattern.hasMatch(contact)) return null;
    return emailError;
  }

  /// True when [raw] is one full address organizers can reply to.
  static bool looksLikeEmail(String raw) {
    final contact = raw.trim();
    return contact.contains('@') && errorText(contact) == null;
  }
}

/// Tenant-overridable copy for [RefugeFeedbackSheet] and [RefugeFeedbackForm].
@immutable
class const RefugeFeedbackCopy({
  final String sheetTitle = 'Member Feedback',
  final String sheetSubtitle = 'Literal, low-pressure feedback',
  final String closeTooltip = 'Close',
  final String starRatingTitle = 'How do you like this community?',
  final String starRatingSubtitle = 'Tap a star (1–5) or pick a category below. Every star has a clear literal meaning — works on Web, PWA, Android & iOS:',
  final String? neutralPromptTitle,
  final String contactLabel = 'Optional name or email (if you would like a reply)',
  final String emptyMessagePrompt = 'Please enter a short note so we can read your thoughts.',
  final String drawButtonLabel = 'Draw / Annotate on Screenshot',
  final String scribblePreviewTitle = 'Scribble Annotated Screenshot',
  final String scribbleRemoveTooltip = 'Remove scribble',
  final String sendPrivateLabel = 'Send Private Feedback',
  final String sendPraiseLabel = 'Share Praise & Encouragement',
  final String praiseSavedMessage =
      'Thank you for your encouragement! Your praise was recorded and shared with our organizers.',
  final String discardDialogTitle = 'Discard unsaved feedback?',
  final String discardDialogBody =
      'You have written a message or drawn on a screenshot that has not been sent yet. '
      'If you leave now, your draft will be discarded.',
  final String discardKeepEditingLabel = 'Keep Editing',
  final String discardConfirmLabel = 'Discard',
  final String recentSubmissionsSubtitle = 'Saved locally so you can review what you entered',
  final DrawingCanvasCopy drawingCanvasCopy = const DrawingCanvasCopy(),
}) {
  /// Returns the prompt title for [sentiment], honoring [neutralPromptTitle].
  String promptTitleFor(RefugeFeedbackSentiment sentiment) =>
      sentiment == RefugeFeedbackSentiment.neutral && neutralPromptTitle != null
      ? neutralPromptTitle!
      : sentiment.promptTitle;
}

/// Immutable local receipt of a submitted feedback note.
@immutable
class const RefugeFeedbackReceipt({
  required final String id,
  required final String message,
  required final String sentimentLabel,
  required final String sentimentEmoji,
  final int? rating,
  final String? contact,
  final bool hasDrawing = false,
  required final DateTime timestamp,
});

/// Payload delivered to [RefugeFeedbackSubmissionSink.submit].
@immutable
class const RefugeFeedbackSubmissionRequest({
  required final RefugeFeedbackSentiment sentiment,
  required final String message,
  required final int rating,
  final String? contact,
  final Uint8List? drawingAttachment,
  required final String submissionId,
});

/// Result returned by [RefugeFeedbackSubmissionSink.submit].
@immutable
class const RefugeFeedbackSubmissionResult({
  final bool isPrivateTriage = false,
  final int? externalReferenceNumber,
  final bool keptDrawing = false,
  final bool hasHostedAttachment = false,
  final String? confirmationMessage,
});

/// I/O boundary for submitting private member feedback.
abstract interface class RefugeFeedbackSubmissionSink {
  Future<RefugeFeedbackSubmissionResult> submit(RefugeFeedbackSubmissionRequest request);
}

/// I/O boundary for loading and persisting local feedback receipts.
abstract interface class RefugeFeedbackReceiptStore {
  Future<List<RefugeFeedbackReceipt>> loadReceipts();
  Future<void> saveReceipt(RefugeFeedbackReceipt receipt);
}

/// In-memory receipt store suitable for standalone use, examples, and tests.
class InMemoryRefugeFeedbackReceiptStore implements RefugeFeedbackReceiptStore {
  InMemoryRefugeFeedbackReceiptStore({List<RefugeFeedbackReceipt>? initialReceipts})
    : _receipts = [...?initialReceipts];

  final List<RefugeFeedbackReceipt> _receipts;

  @override
  Future<List<RefugeFeedbackReceipt>> loadReceipts() async => List.unmodifiable(_receipts);

  @override
  Future<void> saveReceipt(RefugeFeedbackReceipt receipt) async {
    _receipts.removeWhere((existing) => existing.id == receipt.id);
    _receipts.insert(0, receipt);
  }
}

/// Bottom system-bar and keyboard inset math for modal sheets.
abstract final class RefugeFeedbackSystemInsets {
  /// Bottom obstruction for a surface that must clear the navigation bar and
  /// the keyboard. The keyboard covers the bar, so the two are not stacked.
  static double bottom(MediaQueryData mediaQuery) {
    if (mediaQuery.viewInsets.bottom > 0) {
      return mediaQuery.viewInsets.bottom;
    }
    return math.max(mediaQuery.padding.bottom, mediaQuery.viewPadding.bottom);
  }
}

/// Pads [child] once for the bottom system bar or keyboard, then clears that
/// inset on the child's [MediaQuery] so nested lists do not add it again.
class RefugeFeedbackBottomInset extends StatelessWidget {
  const RefugeFeedbackBottomInset({super.key, required this.child});

  final Widget child;

  static const Key insetKey = Key('system_bottom_inset');

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final inset = RefugeFeedbackSystemInsets.bottom(mediaQuery);
    final cleared = mediaQuery.copyWith(
      padding: mediaQuery.padding.copyWith(bottom: 0),
      viewPadding: mediaQuery.viewPadding.copyWith(bottom: 0),
      viewInsets: mediaQuery.viewInsets.copyWith(bottom: 0),
    );
    return Padding(
      key: insetKey,
      padding: .only(bottom: inset),
      child: MediaQuery(data: cleared, child: child),
    );
  }
}
