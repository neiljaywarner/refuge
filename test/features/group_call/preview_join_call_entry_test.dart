import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/group_call/data/stream_video_config.dart';
import 'package:refuge4serverpod/src/features/group_call/domain/preview_join_call.dart';
import 'package:refuge4serverpod/src/features/group_call/presentation/preview_join_call_entry.dart';

const _dummyKey = 'test-key';
const _dummySecret = 'test-secret';

StreamVideoConfig get _configured => StreamVideoConfig.fromMap({
  StreamVideoConfig.apiKeyName: _dummyKey,
  StreamVideoConfig.apiSecretName: _dummySecret,
});

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  test('preview join stays hidden unless the flag, sign-in, and config are present', () {
    expect(
      previewJoinCallSurface(previewEnabled: true, signedIn: true, config: _configured),
      PreviewJoinCallSurface.ready,
    );
    expect(
      previewJoinCallSurface(previewEnabled: false, signedIn: true, config: _configured),
      PreviewJoinCallSurface.hidden,
    );
    expect(
      previewJoinCallSurface(previewEnabled: true, signedIn: false, config: _configured),
      PreviewJoinCallSurface.hidden,
    );
    expect(
      previewJoinCallSurface(previewEnabled: true, signedIn: true, config: StreamVideoConfig.empty),
      PreviewJoinCallSurface.unavailable,
    );
  });

  test('calm defaults keep the microphone and camera off', () {
    const requested = PreviewJoinRequest(startMuted: false, startCameraOff: false);
    final calm = requested.withCalmDefaults;
    expect(calm.startMuted, isTrue);
    expect(calm.startCameraOff, isTrue);
  });

  test('malformed preview links fall back to the default room', () {
    expect(previewCallIdFromLink('https://preview.example/?call=%FF'), 'monthly');
    expect(previewCallIdFromLink('https://preview.example/?call=monthly'), 'monthly');
  });

  testWidgets('entry is visible when preview flag and config are present, muted and camera off', (
    tester,
  ) async {
    PreviewJoinRequest? joined;
    await tester.pumpWidget(
      _host(
        PreviewJoinCallEntry(
          previewEnabled: true,
          signedIn: true,
          config: _configured,
          onJoin: (request) async => joined = request,
        ),
      ),
    );

    expect(find.byKey(const Key('preview_join_call_entry')), findsOneWidget);
    expect(find.byKey(const Key('preview_join_call_button')), findsOneWidget);
    expect(find.text('Join call'), findsOneWidget);
    expect(find.text(_dummyKey), findsNothing);
    expect(find.text(_dummySecret), findsNothing);

    await tester.tap(find.byKey(const Key('preview_join_call_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('preview_join_call_sheet')), findsOneWidget);
    expect(find.byKey(const Key('preview_join_call_muted_status')), findsOneWidget);
    expect(find.byKey(const Key('preview_join_call_camera_status')), findsOneWidget);
    expect(find.text('Microphone off'), findsOneWidget);
    expect(find.text('Camera off'), findsOneWidget);

    await tester.tap(find.byKey(const Key('preview_join_call_confirm_button')));
    await tester.pumpAndSettle();

    expect(joined, isNotNull);
    expect(joined!.startMuted, isTrue);
    expect(joined!.startCameraOff, isTrue);
  });

  testWidgets('production and default builds do not expose the entry', (tester) async {
    await tester.pumpWidget(
      _host(
        PreviewJoinCallEntry(
          previewEnabled: false,
          signedIn: true,
          config: _configured,
          onJoin: (_) async {},
        ),
      ),
    );

    expect(find.byKey(const Key('preview_join_call_entry')), findsNothing);
    expect(find.byKey(const Key('preview_join_call_button')), findsNothing);
    expect(find.text('Join call'), findsNothing);
    expect(find.text(previewJoinCallUnavailableMessage), findsNothing);
  });

  testWidgets('missing config does not crash and shows no secrets or stack traces', (tester) async {
    await tester.pumpWidget(
      _host(
        PreviewJoinCallEntry(
          previewEnabled: true,
          signedIn: true,
          config: StreamVideoConfig.fromMap({StreamVideoConfig.apiSecretName: _dummySecret}),
          onJoin: (_) async {},
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('preview_join_call_unavailable')), findsOneWidget);
    expect(find.text(previewJoinCallUnavailableMessage), findsOneWidget);
    expect(find.text('Join call'), findsNothing);
    expect(find.text(_dummySecret), findsNothing);
    expect(find.textContaining('STREAM_API'), findsNothing);
    expect(find.textContaining('Exception'), findsNothing);
    expect(find.textContaining('Stack'), findsNothing);
    expect(find.textContaining('#0'), findsNothing);
  });

  testWidgets('Join call shows a spinner and ignores a second tap while in flight', (tester) async {
    final gate = Completer<void>();
    var joins = 0;
    await tester.pumpWidget(
      _host(
        PreviewJoinCallEntry(
          previewEnabled: true,
          signedIn: true,
          config: _configured,
          onJoin: (_) async {
            joins++;
            await gate.future;
          },
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('preview_join_call_button')));
    await tester.pumpAndSettle();

    const confirm = Key('preview_join_call_confirm_button');
    await tester.tap(find.byKey(confirm));
    await tester.tap(find.byKey(confirm), warnIfMissed: false);
    await tester.pump();
    await tester.pump();

    expect(joins, 1);
    expect(
      find.descendant(of: find.byKey(confirm), matching: find.byType(CircularProgressIndicator)),
      findsOneWidget,
    );

    gate.complete();
    await tester.pumpAndSettle();
    expect(joins, 1);
  });

  testWidgets('preview link opens the same join sheet without a live Stream call', (tester) async {
    PreviewJoinRequest? opened;
    await tester.pumpWidget(
      _host(
        PreviewJoinCallEntry(
          previewEnabled: true,
          signedIn: true,
          config: _configured,
          onJoin: (_) async {},
          onOpenPreviewLink: (request) async => opened = request,
        ),
      ),
    );

    await tester.enterText(
      find.byKey(const Key('preview_join_call_link_field')),
      'https://preview.example/?call=monthly',
    );
    await tester.tap(find.byKey(const Key('preview_join_call_open_link_button')));
    await tester.pumpAndSettle();

    expect(opened, isNotNull);
    expect(opened!.callId, 'monthly');
    expect(opened!.startMuted, isTrue);
    expect(opened!.startCameraOff, isTrue);
  });

  testWidgets('compact home entry does not paint a pasted page URL', (tester) async {
    await tester.pumpWidget(
      _host(
        PreviewJoinCallEntry(
          previewEnabled: true,
          signedIn: true,
          config: _configured,
          compact: true,
          initialCallId: 'monthly',
          onJoin: (_) async {},
        ),
      ),
    );

    expect(find.byKey(const Key('preview_join_call_button')), findsOneWidget);
    expect(find.byKey(const Key('preview_join_call_link_field')), findsNothing);
    expect(find.textContaining('invite='), findsNothing);
    expect(find.textContaining('https://'), findsNothing);
  });

  testWidgets('join sheet stays reachable at large text scales', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(3)),
          child: child!,
        ),
        home: Scaffold(
          body: PreviewJoinCallEntry(
            previewEnabled: true,
            signedIn: true,
            config: _configured,
            compact: true,
            onJoin: (_) async {},
          ),
        ),
      ),
    );

    final join = find.byKey(const Key('preview_join_call_button'));
    await tester.ensureVisible(join);
    await tester.tap(join);
    await tester.pumpAndSettle();

    final confirm = find.byKey(const Key('preview_join_call_confirm_button'));
    await tester.ensureVisible(confirm);
    expect(confirm, findsOneWidget);
    expect(find.byType(SingleChildScrollView), findsWidgets);
  });
}
