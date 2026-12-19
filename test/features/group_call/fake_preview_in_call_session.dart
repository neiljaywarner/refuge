import 'dart:async';

import 'package:refuge4serverpod/src/features/group_call/domain/preview_in_call.dart';

/// Records in-call commands. Never opens a network socket or Stream client.
class FakePreviewInCallSession implements PreviewInCallSession {
  final commands = <String>[];
  Completer<void>? muteGate;
  Completer<void>? cameraGate;
  Completer<void>? leaveGate;
  Completer<void>? removeGate;
  Object? leaveError;
  Object? muteError;

  @override
  Future<void> setMicrophoneMuted({required bool muted}) async {
    commands.add(muted ? 'microphone:muted' : 'microphone:unmuted');
    final gate = muteGate;
    if (gate != null) await gate.future;
    final error = muteError;
    if (error != null) throw error;
  }

  @override
  Future<void> setCameraEnabled({required bool enabled}) async {
    commands.add(enabled ? 'camera:on' : 'camera:off');
    final gate = cameraGate;
    if (gate != null) await gate.future;
  }

  @override
  Future<void> leave() async {
    commands.add('leave');
    final gate = leaveGate;
    if (gate != null) await gate.future;
    final error = leaveError;
    if (error != null) throw error;
  }

  @override
  Future<void> endCallForEveryone() async {
    commands.add('end');
  }

  @override
  Future<void> removeParticipant(String participantId) async {
    commands.add('remove:$participantId');
    final gate = removeGate;
    if (gate != null) await gate.future;
  }
}
