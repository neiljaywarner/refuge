import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:refuge_image_crop_ui/refuge_image_crop_ui.dart';

Uint8List _samplePhoto() {
  final image = img.Image(width: 128, height: 96);
  img.fill(image, color: img.ColorRgb8(45, 106, 106));
  img.fillRect(image, x1: 0, y1: 0, x2: 40, y2: 40, color: img.ColorRgb8(220, 30, 30));
  return Uint8List.fromList(img.encodePng(image));
}

Future<void> _openCrop(
  WidgetTester tester, {
  required Uint8List bytes,
  required bool circular,
  required ValueSetter<Uint8List?> onResult,
  ImageCropCopy copy = const ImageCropCopy(),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            final result = await RefugeImageCropPage.show(
              context,
              bytes: bytes,
              circular: circular,
              copy: copy,
            );
            onResult(result);
          },
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('tiny byte fixtures bypass the crop editor and return unchanged', (tester) async {
    final tiny = Uint8List.fromList(List<int>.filled(64, 7));
    Uint8List? captured;
    await _openCrop(tester, bytes: tiny, circular: true, onResult: (value) => captured = value);

    expect(find.byKey(const Key('belong_image_crop_page')), findsNothing);
    expect(captured, equals(tiny));
  });

  testWidgets('Belong 1.0 default copy renders and confirms a circular crop', (tester) async {
    Uint8List? captured;
    await _openCrop(
      tester,
      bytes: _samplePhoto(),
      circular: true,
      onResult: (value) => captured = value,
    );

    expect(find.text('Crop photo'), findsOneWidget);
    expect(find.text('Pinch or drag to frame the photo'), findsOneWidget);
    expect(find.text('Use this crop'), findsOneWidget);
    expect(find.byTooltip('Cancel crop'), findsOneWidget);

    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
    await tester.pump();

    await tester.tap(find.byKey(const Key('use_cropped_photo_button')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
    await tester.pump();
    await tester.pump();

    expect(captured, isNotNull);
    expect(captured!.length, greaterThan(32));
    expect(find.byKey(const Key('belong_image_crop_page')), findsNothing);
  });

  testWidgets('cancel returns null without cropping', (tester) async {
    var invoked = false;
    Uint8List? captured;
    await _openCrop(
      tester,
      bytes: _samplePhoto(),
      circular: false,
      onResult: (value) {
        invoked = true;
        captured = value;
      },
    );

    await tester.tap(find.byKey(const Key('cancel_crop_button')));
    await tester.pump();
    await tester.pump();

    expect(invoked, isTrue);
    expect(captured, isNull);
    expect(find.byKey(const Key('belong_image_crop_page')), findsNothing);
  });

  testWidgets('custom tenant ImageCropCopy overrides visible labels', (tester) async {
    await _openCrop(
      tester,
      bytes: _samplePhoto(),
      circular: false,
      copy: const ImageCropCopy(
        title: 'Frame avatar',
        cancelTooltip: 'Dismiss',
        zoomHint: 'Drag to adjust',
        confirmLabel: 'Save crop',
      ),
      onResult: (_) {},
    );

    expect(find.text('Frame avatar'), findsOneWidget);
    expect(find.byTooltip('Dismiss'), findsOneWidget);
    expect(find.text('Drag to adjust'), findsOneWidget);
    expect(find.text('Save crop'), findsOneWidget);
  });
}
