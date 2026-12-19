import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/group_call/data/stream_video_config.dart';
import 'package:refuge4serverpod/src/features/group_call/domain/preview_in_call.dart';
import 'package:refuge4serverpod/src/features/group_call/presentation/preview_in_call_screen.dart';
import 'package:refuge4serverpod/src/features/group_call/presentation/preview_join_call_entry.dart';

import 'fake_preview_in_call_session.dart';

const _participant = PreviewInCallParticipant(id: 'p1', displayName: 'Fellow Member');

StreamVideoConfig get _configured => StreamVideoConfig.fromMap({
  StreamVideoConfig.apiKeyName: 'test-key',
  StreamVideoConfig.apiSecretName: 'test-secret',
});

Future<void> _pumpCall(
  WidgetTester tester, {
  required PreviewInCallController controller,
  VoidCallback? onLeft,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () {
              Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (context) => PreviewInCallScreen(controller: controller, onLeft: onLeft),
                ),
              );
            },
            child: const Text('Open call'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open call'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('control bar shows mute, camera, and leave with accessible labels', (tester) async {
    final session = FakePreviewInCallSession();
    final controller = PreviewInCallController(session: session, isHost: false);
    addTearDown(controller.dispose);

    await _pumpCall(tester, controller: controller);

    expect(find.byKey(const Key('preview_in_call_screen')), findsOneWidget);
    expect(find.byKey(const Key('preview_in_call_mute_button')), findsOneWidget);
    expect(find.byKey(const Key('preview_in_call_camera_button')), findsOneWidget);
    expect(find.byKey(const Key('preview_in_call_leave_button')), findsOneWidget);
    expect(find.text('Unmute'), findsOneWidget);
    expect(find.text('Turn camera on'), findsOneWidget);
    expect(find.text('Leave call'), findsOneWidget);
    expect(find.text('Microphone off'), findsOneWidget);
    expect(find.text('Camera off'), findsOneWidget);
    expect(find.bySemanticsLabel('Unmute'), findsOneWidget);
    expect(find.bySemanticsLabel('Turn camera on'), findsOneWidget);
    expect(find.bySemanticsLabel('Leave call'), findsOneWidget);
    final leave = tester.getSemantics(find.bySemanticsLabel('Leave call')).getSemanticsData();
    expect(leave.hasAction(SemanticsAction.tap), isTrue);
    expect(leave.hint, 'Leaves this preview call only');
  });

  testWidgets('tapping mute and camera updates labels', (tester) async {
    final session = FakePreviewInCallSession();
    final controller = PreviewInCallController(session: session, isHost: false);
    addTearDown(controller.dispose);

    await _pumpCall(tester, controller: controller);

    await tester.tap(find.byKey(const Key('preview_in_call_mute_button')));
    await tester.pumpAndSettle();
    expect(find.text('Mute'), findsOneWidget);
    expect(find.text('Microphone on'), findsOneWidget);
    expect(find.bySemanticsLabel('Mute'), findsOneWidget);

    await tester.tap(find.byKey(const Key('preview_in_call_camera_button')));
    await tester.pumpAndSettle();
    expect(find.text('Turn camera off'), findsOneWidget);
    expect(find.text('Camera on'), findsOneWidget);
    expect(find.bySemanticsLabel('Turn camera off'), findsOneWidget);
    expect(session.commands, ['microphone:unmuted', 'camera:on']);
  });

  testWidgets('leave exits the call screen', (tester) async {
    final session = FakePreviewInCallSession();
    final controller = PreviewInCallController(session: session, isHost: false);
    addTearDown(controller.dispose);
    var left = 0;

    await _pumpCall(tester, controller: controller, onLeft: () => left++);

    await tester.tap(find.byKey(const Key('preview_in_call_leave_button')));
    await tester.pumpAndSettle();

    expect(left, 1);
    expect(find.byKey(const Key('preview_in_call_screen')), findsNothing);
    expect(find.text('Open call'), findsOneWidget);
    expect(session.commands, ['leave']);
  });

  testWidgets('host-only actions are hidden for a non-host', (tester) async {
    final session = FakePreviewInCallSession();
    final controller = PreviewInCallController(
      session: session,
      isHost: false,
      participants: const [_participant],
    );
    addTearDown(controller.dispose);

    await _pumpCall(tester, controller: controller);

    expect(find.byKey(const Key('preview_in_call_end_button')), findsNothing);
    expect(find.byKey(const Key('preview_in_call_remove_button')), findsNothing);
    expect(find.text('End call for everyone'), findsNothing);
    expect(find.text('Remove someone'), findsNothing);
    expect(find.bySemanticsLabel('End call for everyone'), findsNothing);
    expect(find.bySemanticsLabel('Remove someone'), findsNothing);
  });

  testWidgets('host end and remove are visible and confirm before acting', (tester) async {
    final session = FakePreviewInCallSession();
    final controller = PreviewInCallController(
      session: session,
      isHost: true,
      participants: const [_participant],
    );
    addTearDown(controller.dispose);

    await _pumpCall(tester, controller: controller);

    expect(find.byKey(const Key('preview_in_call_end_button')), findsOneWidget);
    expect(find.byKey(const Key('preview_in_call_remove_button')), findsOneWidget);
    expect(find.bySemanticsLabel('End call for everyone'), findsOneWidget);
    expect(find.bySemanticsLabel('Remove someone'), findsOneWidget);

    await tester.tap(find.byKey(const Key('preview_in_call_remove_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('preview_in_call_remove_option_p1')));
    await tester.pumpAndSettle();
    expect(find.text('Remove this person?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('preview_in_call_remove_confirm_button')));
    await tester.pumpAndSettle();
    expect(session.commands, ['remove:p1']);
    expect(find.byKey(const Key('preview_in_call_participant_p1')), findsNothing);

    await tester.tap(find.byKey(const Key('preview_in_call_end_button')));
    await tester.pumpAndSettle();
    expect(find.text('End the call for everyone?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('preview_in_call_end_confirm_button')));
    await tester.pumpAndSettle();
    expect(session.commands, ['remove:p1', 'end']);
    expect(find.byKey(const Key('preview_in_call_screen')), findsNothing);
  });

  testWidgets('cancelling host confirmation does not end or remove', (tester) async {
    final session = FakePreviewInCallSession();
    final controller = PreviewInCallController(
      session: session,
      isHost: true,
      participants: const [_participant],
    );
    addTearDown(controller.dispose);

    await _pumpCall(tester, controller: controller);

    await tester.tap(find.byKey(const Key('preview_in_call_end_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('preview_in_call_confirm_cancel_button')));
    await tester.pumpAndSettle();

    expect(session.commands, isEmpty);
    expect(find.byKey(const Key('preview_in_call_screen')), findsOneWidget);
  });

  testWidgets('join entry opens the in-call screen with a fake session', (tester) async {
    final session = FakePreviewInCallSession();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PreviewJoinCallEntry(
            previewEnabled: true,
            signedIn: true,
            config: _configured,
            inCallSessionFor: (_) => PreviewInCallBinding(session: session),
            onJoin: (_) async {},
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('preview_join_call_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('preview_join_call_confirm_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('preview_in_call_screen')), findsOneWidget);
    expect(find.byKey(const Key('preview_join_call_sheet')), findsNothing);
    expect(find.text('Microphone off'), findsOneWidget);
    expect(find.text('Camera off'), findsOneWidget);
    expect(find.byKey(const Key('preview_in_call_end_button')), findsNothing);

    await tester.tap(find.byKey(const Key('preview_in_call_leave_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('preview_in_call_screen')), findsNothing);
    expect(find.byKey(const Key('preview_join_call_sheet')), findsNothing);
    expect(find.byKey(const Key('preview_join_call_button')), findsOneWidget);
  });

  testWidgets('successful join closes the sheet after a delayed onJoin with an in-call binder', (
    tester,
  ) async {
    final gate = Completer<void>();
    final session = FakePreviewInCallSession();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PreviewJoinCallEntry(
            previewEnabled: true,
            signedIn: true,
            config: _configured,
            inCallSessionFor: (_) => PreviewInCallBinding(session: session),
            onJoin: (_) async {
              await gate.future;
            },
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('preview_join_call_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('preview_join_call_confirm_button')));
    await tester.pump();
    expect(find.byKey(const Key('preview_join_call_sheet')), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('preview_join_call_sheet')), findsNothing);
    expect(find.byKey(const Key('preview_in_call_screen')), findsOneWidget);
  });

  testWidgets('successful join closes the sheet after a delayed onJoin without an in-call binder', (
    tester,
  ) async {
    final gate = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PreviewJoinCallEntry(
            previewEnabled: true,
            signedIn: true,
            config: _configured,
            onJoin: (_) async {
              await gate.future;
            },
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('preview_join_call_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('preview_join_call_confirm_button')));
    await tester.pump();
    expect(find.byKey(const Key('preview_join_call_sheet')), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('preview_join_call_sheet')), findsNothing);
    expect(find.byKey(const Key('preview_in_call_screen')), findsNothing);
  });

  testWidgets('a failed in-call binder keeps the join sheet and shows the failure', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PreviewJoinCallEntry(
            previewEnabled: true,
            signedIn: true,
            config: _configured,
            inCallSessionFor: (_) => throw StateError('no session'),
            onJoin: (_) async {},
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('preview_join_call_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('preview_join_call_confirm_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('preview_join_call_sheet')), findsOneWidget);
    expect(find.byKey(const Key('preview_in_call_screen')), findsNothing);
    expect(find.text('The call could not connect.'), findsOneWidget);
  });

  testWidgets('Back leaves the call and keeps the screen if leave fails', (tester) async {
    final session = FakePreviewInCallSession()..leaveError = Exception('offline');
    final controller = PreviewInCallController(session: session, isHost: false);
    addTearDown(controller.dispose);

    await _pumpCall(tester, controller: controller);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('preview_in_call_screen')), findsOneWidget);
    expect(find.text('Could not leave the call. Try again.'), findsOneWidget);
    expect(session.commands, ['leave']);

    session.leaveError = null;
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('preview_in_call_screen')), findsNothing);
    expect(session.commands, ['leave', 'leave']);
  });

  testWidgets('media buttons disable while a mute command is pending', (tester) async {
    final session = FakePreviewInCallSession()..muteGate = Completer<void>();
    final controller = PreviewInCallController(session: session, isHost: false);
    addTearDown(controller.dispose);

    await _pumpCall(tester, controller: controller);

    await tester.tap(find.byKey(const Key('preview_in_call_mute_button')));
    await tester.pump();

    expect(
      tester
          .widget<FilledButton>(
            find.descendant(
              of: find.byKey(const Key('preview_in_call_camera_button')),
              matching: find.byType(FilledButton),
            ),
          )
          .onPressed,
      isNull,
    );

    session.muteGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Mute'), findsOneWidget);
    expect(find.text('Turn camera on'), findsOneWidget);
  });

  testWidgets('joined route keeps mute state across a parent rebuild', (tester) async {
    final session = FakePreviewInCallSession();
    await tester.pumpWidget(
      MaterialApp(home: PreviewJoinedInCallScreen(session: session, isHost: false)),
    );

    await tester.tap(find.byKey(const Key('preview_in_call_mute_button')));
    await tester.pumpAndSettle();
    expect(find.text('Microphone on'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: PreviewJoinedInCallScreen(session: session, isHost: false),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Microphone on'), findsOneWidget);
    expect(session.commands, ['microphone:unmuted']);
  });
}
