import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/group_call/domain/preview_in_call.dart';
import 'package:refuge4serverpod/src/features/group_call/domain/preview_join_call.dart';

import 'fake_preview_in_call_session.dart';

void main() {
  late FakePreviewInCallSession session;

  setUp(() {
    session = FakePreviewInCallSession();
  });

  PreviewInCallController hostController({
    List<PreviewInCallParticipant> participants = const [
      PreviewInCallParticipant(id: 'p1', displayName: 'Fellow Member'),
    ],
  }) => PreviewInCallController(session: session, isHost: true, participants: participants);

  PreviewInCallController memberController() =>
      PreviewInCallController(session: session, isHost: false);

  test('starts muted with the camera off', () {
    final controller = memberController();
    expect(controller.isMuted, isTrue);
    expect(controller.isCameraOn, isFalse);
    expect(controller.microphoneLabel, 'Unmute');
    expect(controller.cameraLabel, 'Turn camera on');
    expect(controller.status, PreviewInCallStatus.connected);
    controller.dispose();
  });

  test('fromJoin keeps calm muted and camera-off defaults', () {
    final controller = PreviewInCallController.fromJoin(
      session: session,
      isHost: false,
      request: const PreviewJoinRequest(startMuted: false, startCameraOff: false),
    );
    expect(controller.isMuted, isTrue);
    expect(controller.isCameraOn, isFalse);
    controller.dispose();
  });

  test('toggle mute and camera update state and emit session commands', () async {
    final controller = memberController();

    await controller.toggleMute();
    expect(controller.isMuted, isFalse);
    expect(controller.isMicrophoneOn, isTrue);
    expect(session.commands, ['microphone:unmuted']);

    await controller.toggleMute();
    expect(controller.isMuted, isTrue);
    expect(session.commands, ['microphone:unmuted', 'microphone:muted']);

    await controller.toggleCamera();
    expect(controller.isCameraOn, isTrue);
    expect(session.commands.last, 'camera:on');

    await controller.toggleCamera();
    expect(controller.isCameraOn, isFalse);
    expect(session.commands.last, 'camera:off');
    controller.dispose();
  });

  test('leave emits one session command and ignores a second tap', () async {
    session.leaveGate = Completer<void>();
    final controller = memberController();

    final first = controller.leave();
    final second = controller.leave();
    expect(controller.isLeaving, isTrue);
    expect(identical(first, second), isTrue);

    session.leaveGate!.complete();
    await first;
    await second;

    expect(session.commands, ['leave']);
    expect(controller.hasLeft, isTrue);
    expect(controller.status, PreviewInCallStatus.left);

    await controller.leave();
    expect(session.commands, ['leave']);
    controller.dispose();
  });

  test('a synchronous leave throw can be retried', () async {
    session.leaveThrowsSynchronously = true;
    final controller = memberController();

    await controller.leave();
    expect(controller.hasLeft, isFalse);
    expect(controller.isConnected, isTrue);
    expect(controller.message, previewInCallLeaveFailureMessage);
    expect(session.commands, ['leave']);

    session.leaveThrowsSynchronously = false;
    await controller.leave();
    expect(controller.hasLeft, isTrue);
    expect(session.commands, ['leave', 'leave']);
    controller.dispose();
  });

  test('a synchronous end-call throw can be retried', () async {
    session.endThrowsSynchronously = true;
    final controller = hostController();

    await controller.endCallForEveryone();
    expect(controller.hasLeft, isFalse);
    expect(controller.isConnected, isTrue);
    expect(controller.message, previewInCallActionFailureMessage);
    expect(session.commands, ['end']);

    session.endThrowsSynchronously = false;
    await controller.endCallForEveryone();
    expect(controller.hasLeft, isTrue);
    expect(controller.status, PreviewInCallStatus.ended);
    expect(session.commands, ['end', 'end']);
    controller.dispose();
  });

  test('a failed leave stays on the call and can be retried', () async {
    session.leaveError = Exception('offline');
    final controller = memberController();

    await controller.leave();
    expect(controller.hasLeft, isFalse);
    expect(controller.isConnected, isTrue);
    expect(controller.message, previewInCallLeaveFailureMessage);

    session.leaveError = null;
    await controller.leave();
    expect(controller.hasLeft, isTrue);
    expect(session.commands, ['leave', 'leave']);
    controller.dispose();
  });

  test('host end-call emits the session command', () async {
    final controller = hostController();
    await controller.endCallForEveryone();
    expect(session.commands, ['end']);
    expect(controller.status, PreviewInCallStatus.ended);
    expect(controller.hasLeft, isTrue);
    controller.dispose();
  });

  test('host remove participant drops that person from the room', () async {
    final controller = hostController();
    await controller.removeParticipant('p1');
    expect(session.commands, ['remove:p1']);
    expect(controller.participants, isEmpty);
    controller.dispose();
  });

  test('overlapping removals drop each person by id', () async {
    session.removeGate = Completer<void>();
    final controller = hostController(
      participants: const [
        PreviewInCallParticipant(id: 'p1', displayName: 'Fellow Member'),
        PreviewInCallParticipant(id: 'p2', displayName: 'Community Member'),
        PreviewInCallParticipant(id: 'p3', displayName: 'David M.'),
      ],
    );

    final first = controller.removeParticipant('p1');
    final second = controller.removeParticipant('p2');
    expect(session.commands, ['remove:p1', 'remove:p2']);

    session.removeGate!.complete();
    await first;
    await second;

    expect(controller.participants.map((person) => person.id), ['p3']);
    controller.dispose();
  });

  test('a camera tap while mute is pending does not send a camera command', () async {
    session.muteGate = Completer<void>();
    final controller = memberController();

    final mute = controller.toggleMute();
    expect(controller.isMediaBusy, isTrue);
    await controller.toggleCamera();
    expect(session.commands, ['microphone:unmuted']);
    expect(controller.isCameraOn, isFalse);

    session.muteGate!.complete();
    await mute;
    expect(controller.isMuted, isFalse);
    expect(controller.isMediaBusy, isFalse);
    controller.dispose();
  });

  test('a pending media command does not notify after dispose', () async {
    session.muteGate = Completer<void>();
    final controller = memberController();
    var notifications = 0;
    controller.addListener(() => notifications++);

    final mute = controller.toggleMute();
    expect(notifications, 1);
    controller.dispose();
    session.muteGate!.complete();
    await mute;
    expect(notifications, 1);
  });

  test('a pending leave does not notify after dispose', () async {
    session.leaveGate = Completer<void>();
    final controller = memberController();
    var notifications = 0;
    controller.addListener(() => notifications++);

    final leave = controller.leave();
    expect(notifications, 1);
    controller.dispose();
    session.leaveGate!.complete();
    await leave;
    expect(notifications, 1);
  });

  test('non-host cannot invoke host actions', () async {
    final controller = memberController();

    await expectLater(
      controller.endCallForEveryone(),
      throwsA(isA<PreviewInCallHostActionDenied>()),
    );
    await expectLater(
      controller.removeParticipant('p1'),
      throwsA(isA<PreviewInCallHostActionDenied>()),
    );
    expect(session.commands, isEmpty);
    expect(controller.isConnected, isTrue);
    controller.dispose();
  });
}
