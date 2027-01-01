import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:refuge_feedback_ui/refuge_feedback_ui.dart';

void main() => runApp(const RefugeFeedbackExampleApp());

/// In-memory submission sink for the standalone example app and integration tests.
class ExampleFeedbackSubmissionSink implements RefugeFeedbackSubmissionSink {
  final List<RefugeFeedbackSubmissionRequest> submissions = [];

  @override
  Future<RefugeFeedbackSubmissionResult> submit(RefugeFeedbackSubmissionRequest request) async {
    submissions.add(request);
    return RefugeFeedbackSubmissionResult(
      isPrivateTriage: request.sentiment.isPrivateTriage,
      keptDrawing: request.drawingAttachment != null,
    );
  }
}

/// Standalone example app showcasing [RefugeFeedbackSheet].
class RefugeFeedbackExampleApp extends HookWidget {
  const RefugeFeedbackExampleApp({
    super.key,
    this.sink,
    this.receiptStore,
    this.initialTextScale = 1.0,
    this.simulatedPaddingBottom,
    this.simulatedViewPaddingBottom,
    this.simulatedViewInsetsBottom,
  });

  final ExampleFeedbackSubmissionSink? sink;
  final RefugeFeedbackReceiptStore? receiptStore;
  final double initialTextScale;
  final double? simulatedPaddingBottom;
  final double? simulatedViewPaddingBottom;
  final double? simulatedViewInsetsBottom;

  @override
  Widget build(BuildContext context) {
    final activeSink = useMemoized(() => sink ?? ExampleFeedbackSubmissionSink(), [sink]);
    final activeStore = useMemoized(() => receiptStore ?? InMemoryRefugeFeedbackReceiptStore(), [
      receiptStore,
    ]);
    final textScale = useState(initialTextScale);
    final submissionCount = useState(activeSink.submissions.length);

    return MaterialApp(
      title: 'Refuge Feedback UI Example',
      theme: ThemeData(colorSchemeSeed: const Color(0xFF2E7D6B), useMaterial3: true),
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: TextScaler.linear(textScale.value),
            padding: simulatedPaddingBottom != null
                ? media.padding.copyWith(bottom: simulatedPaddingBottom)
                : media.padding,
            viewPadding: simulatedViewPaddingBottom != null
                ? media.viewPadding.copyWith(bottom: simulatedViewPaddingBottom)
                : media.viewPadding,
            viewInsets: simulatedViewInsetsBottom != null
                ? media.viewInsets.copyWith(bottom: simulatedViewInsetsBottom)
                : media.viewInsets,
          ),
          child: child!,
        );
      },
      home: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('Refuge Feedback UI Example')),
          body: Padding(
            padding: const .all(20),
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(
                  'Submitted notes: ${submissionCount.value}',
                  key: const Key('example_submission_count'),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      key: const Key('example_open_feedback_button'),
                      onPressed: () async {
                        await RefugeFeedbackSheet.show(
                          context,
                          submissionSink: activeSink,
                          receiptStore: activeStore,
                        );
                        submissionCount.value = activeSink.submissions.length;
                      },
                      child: const Text('Open Private Feedback Sheet'),
                    ),
                    OutlinedButton(
                      key: const Key('example_toggle_large_text_button'),
                      onPressed: () {
                        textScale.value = textScale.value > 1.5 ? 1.0 : 2.0;
                      },
                      child: Text('Text scale: ${textScale.value.toStringAsFixed(1)}x'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
