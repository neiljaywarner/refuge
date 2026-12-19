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
  Object? endError;
  Object? muteError;
  bool leaveThrowsSynchronously = false;
  bool endThrowsSynchronously = false;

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
  Future<void> leave() {
    commands.add('leave');
    if (leaveThrowsSynchronously) throw StateError('sync leave');
    return _leave();
  }

  Future<void> _leave() async {
    final gate = leaveGate;
    if (gate != null) await gate.future;
    final error = leaveError;
    if (error != null) throw error;
  }

  @override
  Future<void> endCallForEveryone() {
    commands.add('end');
    if (endThrowsSynchronously) throw StateError('sync end');
    return _end();
  }

  Future<void> _end() async {
    final error = endError;
    if (error != null) throw error;
  }

  @override
  Future<void> removeParticipant(String participantId) async {
    commands.add('remove:$participantId');
    final gate = removeGate;
    if (gate != null) await gate.future;
  }
}
