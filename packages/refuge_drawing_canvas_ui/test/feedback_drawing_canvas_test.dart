import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_drawing_canvas_ui/refuge_drawing_canvas_ui.dart';

const _samplePng = <int>[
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
];

void main() {
  group('FeedbackScreenshotFrame', () {
    test('portrait screenshot stays portrait inside a desktop column', () {
      final size = FeedbackScreenshotFrame.canvasSize(
        imageWidth: 390,
        imageHeight: 844,
        screen: const Size(1400, 900),
        availableWidth: 1400,
      );

      expect(size.width, lessThanOrEqualTo(FeedbackScreenshotFrame.maxColumnWidth));
      expect(size.height, greaterThan(size.width));
      expect(size.width / size.height, closeTo(390 / 844, 0.02));
    });

    test('containRect keeps the whole image inside a short wide canvas', () {
      final rect = FeedbackScreenshotFrame.containRect(
        image: const Size(390, 844),
        canvas: const Size(800, 220),
      );

      expect(rect.height, closeTo(220, 0.1));
      expect(rect.width, lessThan(800));
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(800));
    });
  });

  group('FeedbackDrawingCanvas', () {
    testWidgets('draws strokes, exports PNG bytes, undoes, and clears', (tester) async {
      final key = GlobalKey<FeedbackDrawingCanvasState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: FeedbackDrawingCanvas(key: key, canvasHeight: 200)),
        ),
      );
      await tester.pumpAndSettle();

      final touchArea = find.byKey(const Key('feedback_drawing_touch_area'));
      expect(touchArea, findsOneWidget);

      await tester.drag(touchArea, const Offset(40, 30));
      await tester.pumpAndSettle();
      expect(key.currentState?.strokes.length, 1);
      expect(find.text('Feedback drawing canvas, 1 stroke'), findsOneWidget);

      final bytes = await key.currentState?.exportPngBytes(width: 100, height: 100);
      expect(bytes, isNotNull);
      expect(bytes!.length, greaterThan(0));

      key.currentState?.undo();
      await tester.pumpAndSettle();
      expect(key.currentState?.strokes, isEmpty);
      expect(find.text('Feedback drawing canvas, 0 strokes'), findsOneWidget);
    });
  });

  group('FeedbackDrawingDialog', () {
    testWidgets('announces captured screenshot and resists outer barrier taps', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => FeedbackDrawingDialog.show(
                  context,
                  screenshotBytes: Uint8List.fromList(_samplePng),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Draw / Annotate Feedback'), findsOneWidget);
      expect(find.textContaining('Annotating a screenshot of this screen'), findsOneWidget);
      expect(find.byTooltip('Close drawing'), findsOneWidget);

      await tester.drag(find.byKey(const Key('feedback_drawing_touch_area')), const Offset(30, 30));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();

      expect(find.text('Draw / Annotate Feedback'), findsOneWidget);
      expect(find.text('Feedback drawing canvas, 1 stroke'), findsOneWidget);
    });

    testWidgets('custom tenant DrawingCanvasCopy overrides visible labels', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => FeedbackDrawingDialog.show(
                  context,
                  copy: const DrawingCanvasCopy(
                    dialogTitle: 'Sketch a note',
                    closeTooltip: 'Dismiss sketch',
                    blankPrompt: 'Highlight what you noticed.',
                    cancelLabel: 'Discard',
                    attachLabel: 'Save sketch',
                    canvasLabelPrefix: 'Sketch pad',
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Sketch a note'), findsOneWidget);
      expect(find.byTooltip('Dismiss sketch'), findsOneWidget);
      expect(find.text('Highlight what you noticed.'), findsOneWidget);
      expect(find.text('Discard'), findsOneWidget);
      expect(find.text('Save sketch'), findsOneWidget);
      expect(find.text('Sketch pad, 0 strokes'), findsOneWidget);
    });
  });
}
