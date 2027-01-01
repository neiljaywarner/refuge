import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:refuge_feedback_ui/refuge_feedback_ui.dart';
import 'package:refuge_feedback_ui_example/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('verifies safe-area layout above nav bar and with keyboard open', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const RefugeFeedbackExampleApp(
        simulatedPaddingBottom: 0,
        simulatedViewPaddingBottom: 48,
        simulatedViewInsetsBottom: 0,
      ),
    );
    await tester.tap(find.byKey(const Key('example_open_feedback_button')));
    await tester.pumpAndSettle();

    final navInset = tester.widget<Padding>(find.byKey(RefugeFeedbackBottomInset.insetKey));
    expect(navInset.padding, const EdgeInsets.only(bottom: 48));
    final sheetRect = tester.getRect(find.byType(RefugeFeedbackSheet));
    expect(800 - sheetRect.bottom, greaterThanOrEqualTo(48));

    // Close and reopen with keyboard replacing nav bar
    await tester.tap(find.byKey(const Key('close_feedback_sheet_button')));
    await tester.pumpAndSettle();

    await tester.pumpWidget(
      const RefugeFeedbackExampleApp(
        simulatedPaddingBottom: 0,
        simulatedViewPaddingBottom: 48,
        simulatedViewInsetsBottom: 280,
      ),
    );
    await tester.tap(find.byKey(const Key('example_open_feedback_button')));
    await tester.pumpAndSettle();

    final keyboardInset = tester.widget<Padding>(find.byKey(RefugeFeedbackBottomInset.insetKey));
    expect(keyboardInset.padding, const EdgeInsets.only(bottom: 280));
  });

  testWidgets('verifies drawing canvas attachment end-to-end', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final sink = ExampleFeedbackSubmissionSink();
    await tester.pumpWidget(RefugeFeedbackExampleApp(sink: sink));
    await tester.tap(find.byKey(const Key('example_open_feedback_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('open_feedback_drawing_button')));
    await tester.pumpAndSettle();

    final canvasFinder = find.byKey(const Key('feedback_drawing_touch_area'));
    expect(canvasFinder, findsOneWidget);
    final canvasCenter = tester.getCenter(canvasFinder);
    final gesture = await tester.startGesture(canvasCenter);
    await gesture.moveBy(const Offset(40, 25));
    await gesture.up();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('drawing_dialog_attach_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('attached_scribble_preview_container')), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('feedback_message_input')),
      'Annotated layout issue',
    );
    await tester.tap(find.byKey(const Key('submit_feedback_button')));
    await tester.pumpAndSettle();

    expect(sink.submissions, hasLength(1));
    expect(sink.submissions.first.drawingAttachment, isNotNull);
    expect(sink.submissions.first.drawingAttachment!.isNotEmpty, isTrue);
  });

  testWidgets('verifies form validation for empty note and malformed contact email', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final sink = ExampleFeedbackSubmissionSink();
    await tester.pumpWidget(RefugeFeedbackExampleApp(sink: sink));
    await tester.tap(find.byKey(const Key('example_open_feedback_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('submit_feedback_button')));
    await tester.pumpAndSettle();
    expect(sink.submissions, isEmpty);
    expect(find.text('Please enter a short note so we can read your thoughts.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('feedback_message_input')),
      'Clearer labels on settings',
    );
    await tester.enterText(find.byKey(const Key('feedback_contact_input')), 'broken@address');
    await tester.pumpAndSettle();
    expect(find.text(RefugeFeedbackContactValidator.emailError), findsOneWidget);

    await tester.tap(find.byKey(const Key('submit_feedback_button')));
    await tester.pumpAndSettle();
    expect(sink.submissions, isEmpty);

    await tester.enterText(find.byKey(const Key('feedback_contact_input')), 'tester@example.com');
    await tester.tap(find.byKey(const Key('submit_feedback_button')));
    await tester.pumpAndSettle();

    expect(sink.submissions, hasLength(1));
    expect(sink.submissions.first.contact, 'tester@example.com');
    expect(find.byKey(const Key('recent_submissions_history_card')), findsOneWidget);
  });

  testWidgets('verifies 2.0x text scale renders cleanly without overflow', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final overflowErrors = <FlutterErrorDetails>[];
    final previousOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exceptionAsString().contains('overflowed')) {
        overflowErrors.add(details);
        return;
      }
      previousOnError?.call(details);
    };
    addTearDown(() => FlutterError.onError = previousOnError);

    await tester.pumpWidget(
      const RefugeFeedbackExampleApp(initialTextScale: 2.0, simulatedViewPaddingBottom: 34),
    );
    await tester.tap(find.byKey(const Key('example_open_feedback_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('star_rating_bar')), findsOneWidget);
    expect(find.byKey(const Key('close_feedback_sheet_button')), findsOneWidget);
    expect(overflowErrors, isEmpty);
  });
}
