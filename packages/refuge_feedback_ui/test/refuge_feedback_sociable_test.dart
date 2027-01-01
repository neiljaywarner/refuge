import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_drawing_canvas_ui/refuge_drawing_canvas_ui.dart';
import 'package:refuge_feedback_ui/refuge_feedback_ui.dart';

class _FakeFeedbackSubmissionSink implements RefugeFeedbackSubmissionSink {
  final List<RefugeFeedbackSubmissionRequest> requests = [];
  Object? errorToThrow;
  Completer<void>? holdSubmit;

  @override
  Future<RefugeFeedbackSubmissionResult> submit(RefugeFeedbackSubmissionRequest request) async {
    requests.add(request);
    if (holdSubmit != null) {
      await holdSubmit!.future;
    }
    if (errorToThrow != null) {
      throw errorToThrow!;
    }
    return RefugeFeedbackSubmissionResult(
      isPrivateTriage: request.sentiment.isPrivateTriage,
      keptDrawing: request.drawingAttachment != null,
    );
  }
}

void main() {
  Future<void> openFeedbackSheet(
    WidgetTester tester, {
    required RefugeFeedbackSubmissionSink sink,
    RefugeFeedbackReceiptStore? receiptStore,
    double paddingBottom = 0,
    double viewPaddingBottom = 0,
    double viewInsetsBottom = 0,
    double textScale = 1.0,
    Size surfaceSize = const Size(400, 800),
  }) async {
    tester.view.physicalSize = surfaceSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) {
          final media = MediaQuery.of(context);
          return MediaQuery(
            data: media.copyWith(
              padding: media.padding.copyWith(top: 24, bottom: paddingBottom),
              viewPadding: media.viewPadding.copyWith(top: 24, bottom: viewPaddingBottom),
              viewInsets: media.viewInsets.copyWith(bottom: viewInsetsBottom),
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          );
        },
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              key: const Key('open_sheet_button'),
              onPressed: () => RefugeFeedbackSheet.show(
                context,
                submissionSink: sink,
                receiptStore: receiptStore,
              ),
              child: const Text('Open sheet'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('open_sheet_button')));
    await tester.pumpAndSettle();
  }

  Future<void> openTabbedFeedbackSheet(
    WidgetTester tester, {
    required RefugeFeedbackSubmissionSink sink,
    Future<Uint8List?> Function(BuildContext context, Uint8List? screenshotBytes)?
    onOpenDrawingDialog,
    Size surfaceSize = const Size(800, 1400),
  }) async {
    tester.view.physicalSize = surfaceSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RefugeFeedbackSheet(
            submissionSink: sink,
            initialTabIndex: 1,
            onCaptureScreenshot: (_) async => null,
            onOpenDrawingDialog: onOpenDrawingDialog,
            leadingTab: RefugeFeedbackLeadingTab(
              label: 'Vote on Features',
              tabKey: const Key('tab_feature_voting'),
              webIdentifier: 'tab_vote_on_features',
              builder: (_) => const Center(child: Text('Voting board')),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> switchToVotingTab(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('tab_feature_voting')));
    await tester.pumpAndSettle();
    expect(find.text('Voting board'), findsOneWidget);
  }

  Future<void> switchToFeedbackTab(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('tab_private_feedback')));
    await tester.pumpAndSettle();
  }

  group('BDD Safe-area scenarios (ported from feedback_sheet_safe_area.feature)', () {
    testWidgets('The feedback sheet clears the navigation bar', (tester) async {
      final sink = _FakeFeedbackSubmissionSink();
      await openFeedbackSheet(tester, sink: sink, paddingBottom: 0, viewPaddingBottom: 48);

      final inset = tester.widget<Padding>(find.byKey(RefugeFeedbackBottomInset.insetKey));
      expect(inset.padding, const EdgeInsets.only(bottom: 48));

      final sheet = tester.getRect(find.byType(RefugeFeedbackSheet));
      expect(800 - sheet.bottom, greaterThanOrEqualTo(48));

      final list = tester.widget<ListView>(find.byType(ListView).first);
      expect(list.padding, const EdgeInsets.fromLTRB(16, 16, 16, 24));
    });

    testWidgets('The feedback sheet is not padded twice', (tester) async {
      final sink = _FakeFeedbackSubmissionSink();
      await openFeedbackSheet(tester, sink: sink, paddingBottom: 48, viewPaddingBottom: 48);

      final inset = tester.widget<Padding>(find.byKey(RefugeFeedbackBottomInset.insetKey));
      expect(inset.padding, const EdgeInsets.only(bottom: 48));

      final list = tester.widget<ListView>(find.byType(ListView).first);
      expect(list.padding, const EdgeInsets.fromLTRB(16, 16, 16, 24));
    });

    testWidgets('The keyboard replaces the navigation bar on the sheet', (tester) async {
      final sink = _FakeFeedbackSubmissionSink();
      await openFeedbackSheet(
        tester,
        sink: sink,
        paddingBottom: 0,
        viewPaddingBottom: 48,
        viewInsetsBottom: 300,
      );

      final inset = tester.widget<Padding>(find.byKey(RefugeFeedbackBottomInset.insetKey));
      expect(inset.padding, const EdgeInsets.only(bottom: 300));
    });
  });

  group('Sociable form validation, submission, and receipts', () {
    testWidgets('blocks empty note and invalid email, then submits valid private feedback', (
      tester,
    ) async {
      final sink = _FakeFeedbackSubmissionSink();
      final receipts = InMemoryRefugeFeedbackReceiptStore();
      await openFeedbackSheet(
        tester,
        sink: sink,
        receiptStore: receipts,
        surfaceSize: const Size(800, 1400),
      );

      // Empty message validation
      await tester.tap(find.byKey(const Key('submit_feedback_button')));
      await tester.pumpAndSettle();
      expect(sink.requests, isEmpty);
      expect(find.byKey(const Key('feedback_success_banner')), findsOneWidget);
      expect(find.text('Please enter a short note so we can read your thoughts.'), findsOneWidget);

      // Select Bug / Confusing and enter valid message + malformed email
      await tester.tap(find.byKey(const Key('sentiment_sad')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('feedback_message_input')),
        'Button label was hard to read in dark mode.',
      );
      await tester.enterText(find.byKey(const Key('feedback_contact_input')), 'bad@email');
      await tester.pumpAndSettle();
      expect(find.text(RefugeFeedbackContactValidator.emailError), findsOneWidget);

      await tester.tap(find.byKey(const Key('submit_feedback_button')));
      await tester.pumpAndSettle();
      expect(sink.requests, isEmpty);

      // Fix email and submit
      await tester.enterText(find.byKey(const Key('feedback_contact_input')), 'tester@example.com');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('submit_feedback_button')));
      await tester.pumpAndSettle();

      expect(sink.requests, hasLength(1));
      expect(sink.requests.first.sentiment, RefugeFeedbackSentiment.sad);
      expect(sink.requests.first.message, 'Button label was hard to read in dark mode.');
      expect(sink.requests.first.contact, 'tester@example.com');
      expect(find.text('Thanks! Your note was saved for organizers.'), findsOneWidget);
      expect(find.byKey(const Key('recent_submissions_history_card')), findsOneWidget);
      expect(find.text('Your Recent Submissions (1)'), findsOneWidget);
    });

    testWidgets('preserves draft when submission sink throws an exception', (tester) async {
      final sink = _FakeFeedbackSubmissionSink()..errorToThrow = Exception('network offline');
      await openFeedbackSheet(tester, sink: sink, surfaceSize: const Size(800, 1400));

      await tester.enterText(
        find.byKey(const Key('feedback_message_input')),
        'Keep my draft safe on failure',
      );
      await tester.tap(find.byKey(const Key('submit_feedback_button')));
      await tester.pumpAndSettle();

      expect(find.textContaining('safely preserved so you can retry'), findsOneWidget);
      expect(find.text('Keep my draft safe on failure'), findsOneWidget);
    });
  });

  group('Star rating independence and draft protection', () {
    testWidgets('explicit star pick is not reset when choosing a different sentiment', (
      tester,
    ) async {
      final sink = _FakeFeedbackSubmissionSink();
      await openFeedbackSheet(tester, sink: sink, surfaceSize: const Size(800, 1400));

      await tester.tap(find.byKey(const Key('star_rating_5')));
      await tester.pumpAndSettle();
      expect(find.text('5 ★ · Love it! Works great'), findsOneWidget);

      await tester.tap(find.byKey(const Key('sentiment_sad')));
      await tester.pumpAndSettle();
      expect(find.text('5 ★ · Love it! Works great'), findsOneWidget);
    });

    testWidgets('empty sheet closes immediately; draft prompts discard dialog', (tester) async {
      final sink = _FakeFeedbackSubmissionSink();
      await openFeedbackSheet(tester, sink: sink, surfaceSize: const Size(800, 1400));

      await tester.tap(find.byKey(const Key('close_feedback_sheet_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('confirm_discard_feedback_dialog')), findsNothing);
      expect(find.byKey(const Key('close_feedback_sheet_button')), findsNothing);

      // Reopen and type a draft
      await tester.tap(find.byKey(const Key('open_sheet_button')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('feedback_message_input')), 'Unsaved draft');
      await tester.tap(find.byKey(const Key('close_feedback_sheet_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('confirm_discard_feedback_dialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('discard_feedback_cancel_button')));
      await tester.pumpAndSettle();
      expect(find.text('Unsaved draft'), findsOneWidget);

      await tester.tap(find.byKey(const Key('close_feedback_sheet_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('discard_feedback_confirm_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('close_feedback_sheet_button')), findsNothing);
    });
  });

  group('Tab switch keeps feedback draft and submission state', () {
    testWidgets('typed draft, stars, and in-flight submit survive a tab switch', (tester) async {
      final sink = _FakeFeedbackSubmissionSink()..holdSubmit = Completer<void>();
      await openTabbedFeedbackSheet(tester, sink: sink);

      await tester.tap(find.byKey(const Key('star_rating_2')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('feedback_message_input')),
        'Draft that must survive a tab switch',
      );
      await tester.enterText(find.byKey(const Key('feedback_contact_input')), 'tester@example.com');
      await tester.pumpAndSettle();

      await switchToVotingTab(tester);
      await switchToFeedbackTab(tester);

      expect(find.text('Draft that must survive a tab switch'), findsOneWidget);
      expect(find.text('2 ★ · Frustrating / Needs work'), findsOneWidget);
      expect(find.text('tester@example.com'), findsOneWidget);

      await tester.tap(find.byKey(const Key('submit_feedback_button')));
      await tester.pump();
      expect(find.byIcon(Icons.hourglass_empty_rounded), findsOneWidget);

      await switchToVotingTab(tester);
      await tester.tap(find.byKey(const Key('close_feedback_sheet_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('close_feedback_sheet_button')), findsOneWidget);
      expect(find.byKey(const Key('confirm_discard_feedback_dialog')), findsNothing);

      sink.holdSubmit!.complete();
      await tester.pumpAndSettle();
      await switchToFeedbackTab(tester);

      expect(sink.requests, hasLength(1));
      expect(sink.requests.first.message, 'Draft that must survive a tab switch');
      expect(find.text('Thanks! Your note was saved for organizers.'), findsOneWidget);
      expect(find.byIcon(Icons.hourglass_empty_rounded), findsNothing);
    });

    testWidgets('attached drawing survives a tab switch and return', (tester) async {
      final sink = _FakeFeedbackSubmissionSink();
      final fakePng = Uint8List.fromList(const [
        0x89,
        0x50,
        0x4E,
        0x47,
        0x0D,
        0x0A,
        0x1A,
        0x0A,
        0x00,
        0x00,
        0x00,
        0x0D,
        0x49,
        0x48,
        0x44,
        0x52,
        0x00,
        0x00,
        0x00,
        0x01,
        0x00,
        0x00,
        0x00,
        0x01,
        0x08,
        0x06,
        0x00,
        0x00,
        0x00,
        0x1F,
        0x15,
        0xC4,
        0x89,
        0x00,
        0x00,
        0x00,
        0x0A,
        0x49,
        0x44,
        0x41,
        0x54,
        0x78,
        0x9C,
        0x63,
        0x00,
        0x01,
        0x00,
        0x00,
        0x05,
        0x00,
        0x01,
        0x0D,
        0x0A,
        0x2D,
        0xB4,
        0x00,
        0x00,
        0x00,
        0x00,
        0x49,
        0x45,
        0x4E,
        0x44,
        0xAE,
        0x42,
        0x60,
        0x82,
      ]);

      await openTabbedFeedbackSheet(
        tester,
        sink: sink,
        onOpenDrawingDialog: (context, bytes) async => fakePng,
      );

      await tester.tap(find.byKey(const Key('open_feedback_drawing_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('attached_scribble_preview_container')), findsOneWidget);

      await switchToVotingTab(tester);
      await switchToFeedbackTab(tester);

      expect(find.byKey(const Key('attached_scribble_preview_container')), findsOneWidget);
      await tester.tap(find.byKey(const Key('close_feedback_sheet_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('confirm_discard_feedback_dialog')), findsOneWidget);
    });
  });

  group('Drawing canvas attachment and 2.0x text scale', () {
    testWidgets('attaches scribble from drawing canvas and delivers bytes to sink', (tester) async {
      final sink = _FakeFeedbackSubmissionSink();
      // Minimal valid 1x1 transparent PNG
      final fakePng = Uint8List.fromList(const [
        0x89,
        0x50,
        0x4E,
        0x47,
        0x0D,
        0x0A,
        0x1A,
        0x0A,
        0x00,
        0x00,
        0x00,
        0x0D,
        0x49,
        0x48,
        0x44,
        0x52,
        0x00,
        0x00,
        0x00,
        0x01,
        0x00,
        0x00,
        0x00,
        0x01,
        0x08,
        0x06,
        0x00,
        0x00,
        0x00,
        0x1F,
        0x15,
        0xC4,
        0x89,
        0x00,
        0x00,
        0x00,
        0x0A,
        0x49,
        0x44,
        0x41,
        0x54,
        0x78,
        0x9C,
        0x63,
        0x00,
        0x01,
        0x00,
        0x00,
        0x05,
        0x00,
        0x01,
        0x0D,
        0x0A,
        0x2D,
        0xB4,
        0x00,
        0x00,
        0x00,
        0x00,
        0x49,
        0x45,
        0x4E,
        0x44,
        0xAE,
        0x42,
        0x60,
        0x82,
      ]);

      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RefugeFeedbackSheet(
              submissionSink: sink,
              onCaptureScreenshot: (_) async => null,
              onOpenDrawingDialog: (context, bytes) async => fakePng,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('open_feedback_drawing_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('attached_scribble_preview_container')), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('feedback_message_input')),
        'See attached scribble',
      );
      await tester.tap(find.byKey(const Key('submit_feedback_button')));
      await tester.pumpAndSettle();

      expect(sink.requests, hasLength(1));
      expect(sink.requests.first.drawingAttachment, equals(fakePng));
      expect(find.byKey(const Key('attached_scribble_preview_container')), findsNothing);
    });

    testWidgets('opens real FeedbackDrawingDialog from refuge_drawing_canvas_ui', (tester) async {
      final sink = _FakeFeedbackSubmissionSink();
      await openFeedbackSheet(tester, sink: sink, surfaceSize: const Size(800, 1400));

      await tester.tap(find.byKey(const Key('open_feedback_drawing_button')));
      await tester.pumpAndSettle();
      expect(find.byType(FeedbackDrawingDialog), findsOneWidget);
      expect(find.byKey(const Key('feedback_drawing_touch_area')), findsOneWidget);

      await tester.tap(find.byKey(const Key('drawing_dialog_cancel_button')));
      await tester.pumpAndSettle();
      expect(find.byType(FeedbackDrawingDialog), findsNothing);
    });

    testWidgets('renders without overflow at 2.0x text scale on phone viewport', (tester) async {
      final errors = <FlutterErrorDetails>[];
      final previousOnError = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = previousOnError);

      final sink = _FakeFeedbackSubmissionSink();
      await openFeedbackSheet(
        tester,
        sink: sink,
        textScale: 2.0,
        surfaceSize: const Size(390, 844),
        viewPaddingBottom: 34,
      );

      expect(find.byKey(const Key('star_rating_bar')), findsOneWidget);
      expect(find.byKey(const Key('close_feedback_sheet_button')), findsOneWidget);
      expect(errors.where((e) => e.exceptionAsString().contains('overflowed')), isEmpty);
    });
  });
}
