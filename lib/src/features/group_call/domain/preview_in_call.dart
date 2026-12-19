import 'package:flutter/foundation.dart';

import 'preview_join_call.dart';

/// Calm copy when leave, mute, camera, or a host action fails.
const previewInCallActionFailureMessage = 'That did not work. Try again.';

/// Calm copy when leave fails. The person stays on the call screen.
const previewInCallLeaveFailureMessage = 'Could not leave the call. Try again.';

/// Calm copy when a non-host tries a host-only action.
const previewInCallHostOnlyMessage = 'Only the host can do that.';

/// Someone else in the preview room. Names stay short and never include email.
class const PreviewInCallParticipant({required final String id, required final String displayName});

/// Commands a preview in-call session can run.
///
/// Tests inject a fake. This interface never talks to a live Stream SDK.
abstract interface class PreviewInCallSession {
  Future<void> setMicrophoneMuted({required bool muted});

  Future<void> setCameraEnabled({required bool enabled});

  Future<void> leave();

  Future<void> endCallForEveryone();

  Future<void> removeParticipant(String participantId);
}

/// Thrown when a non-host invokes end-call or remove-participant.
class const PreviewInCallHostActionDenied() implements Exception {
  @override
  String toString() => previewInCallHostOnlyMessage;
}

/// Where the local person is in the preview call.
enum PreviewInCallStatus { connected, leaving, left, ended }

/// In-call controller for a ~10-person preview call (#877).
///
/// Starts muted with the camera off, matching [PreviewJoinRequest] calm
/// defaults. Host actions refuse to run when [isHost] is false. Leave is
/// async-safe: a second tap while leave is in flight reuses the same future.
class PreviewInCallController extends ChangeNotifier {
  PreviewInCallController({
    required this.session,
    required this.isHost,
    List<PreviewInCallParticipant> participants = const [],
    bool startMuted = true,
    bool startCameraOff = true,
  }) : _participants = List<PreviewInCallParticipant>.of(participants),
       _muted = startMuted,
       _cameraOn = !startCameraOff;

  /// Calm defaults from a preview join: muted, camera off.
  factory PreviewInCallController.fromJoin({
    required PreviewInCallSession session,
    required bool isHost,
    PreviewJoinRequest request = const PreviewJoinRequest(),
    List<PreviewInCallParticipant> participants = const [],
  }) {
    final calm = request.withCalmDefaults;
    return PreviewInCallController(
      session: session,
      isHost: isHost,
      participants: participants,
      startMuted: calm.startMuted,
      startCameraOff: calm.startCameraOff,
    );
  }

  final PreviewInCallSession session;
  final bool isHost;
  final List<PreviewInCallParticipant> _participants;

  bool _muted;
  bool _cameraOn;
  PreviewInCallStatus _status = PreviewInCallStatus.connected;
  String? _message;
  bool _mediaBusy = false;
  Future<void>? _leaveFuture;
  Future<void>? _endFuture;

  bool get isMuted => _muted;

  bool get isMicrophoneOn => !_muted;

  bool get isCameraOn => _cameraOn;

  PreviewInCallStatus get status => _status;

  String? get message => _message;

  List<PreviewInCallParticipant> get participants => List.unmodifiable(_participants);

  bool get isLeaving => _status == PreviewInCallStatus.leaving;

  bool get hasLeft => _status == PreviewInCallStatus.left || _status == PreviewInCallStatus.ended;

  bool get isConnected => _status == PreviewInCallStatus.connected;

  String get microphoneLabel => _muted ? 'Unmute' : 'Mute';

  String get cameraLabel => _cameraOn ? 'Turn camera off' : 'Turn camera on';

  String get microphoneStatusLabel => _muted ? 'Microphone off' : 'Microphone on';

  String get cameraStatusLabel => _cameraOn ? 'Camera on' : 'Camera off';

  Future<void> toggleMute() => setMuted(!_muted);

  Future<void> toggleCamera() => setCameraOn(!_cameraOn);

  Future<void> setMuted(bool muted) => _setMedia(
    unchanged: _muted == muted,
    apply: () => session.setMicrophoneMuted(muted: muted),
    commit: () => _muted = muted,
  );

  Future<void> setCameraOn(bool enabled) => _setMedia(
    unchanged: _cameraOn == enabled,
    apply: () => session.setCameraEnabled(enabled: enabled),
    commit: () => _cameraOn = enabled,
  );

  Future<void> _setMedia({
    required bool unchanged,
    required Future<void> Function() apply,
    required VoidCallback commit,
  }) async {
    if (!isConnected || _mediaBusy || unchanged) return;
    _mediaBusy = true;
    try {
      await apply();
      commit();
      _message = null;
      notifyListeners();
    } catch (_) {
      _message = previewInCallActionFailureMessage;
      notifyListeners();
    } finally {
      _mediaBusy = false;
    }
  }

  /// Leaves this person only. A second tap while leave is in flight waits on
  /// the same future and does not call the session again.
  Future<void> leave() {
    final existing = _leaveFuture;
    if (existing != null) return existing;
    if (hasLeft) return Future<void>.value();
    final pending = _leaveBody();
    _leaveFuture = pending;
    return pending;
  }

  Future<void> _leaveBody() async {
    _status = PreviewInCallStatus.leaving;
    _message = null;
    notifyListeners();
    try {
      await session.leave();
      _status = PreviewInCallStatus.left;
    } catch (_) {
      _status = PreviewInCallStatus.connected;
      _message = previewInCallLeaveFailureMessage;
      _leaveFuture = null;
    }
    notifyListeners();
  }

  /// Host-only. Ends the call for everyone still in the room.
  Future<void> endCallForEveryone() {
    if (!isHost) {
      return Future<void>.error(const PreviewInCallHostActionDenied());
    }
    final existing = _endFuture;
    if (existing != null) return existing;
    if (hasLeft) return Future<void>.value();
    final pending = _endBody();
    _endFuture = pending;
    return pending;
  }

  Future<void> _endBody() async {
    _status = PreviewInCallStatus.leaving;
    _message = null;
    notifyListeners();
    try {
      await session.endCallForEveryone();
      _status = PreviewInCallStatus.ended;
    } catch (_) {
      _status = PreviewInCallStatus.connected;
      _message = previewInCallActionFailureMessage;
      _endFuture = null;
    }
    notifyListeners();
  }

  /// Host-only. Removes [participantId] from this call.
  Future<void> removeParticipant(String participantId) async {
    if (!isHost) {
      throw const PreviewInCallHostActionDenied();
    }
    if (!isConnected) return;
    final index = _participants.indexWhere((person) => person.id == participantId);
    if (index < 0) return;
    try {
      await session.removeParticipant(participantId);
      _participants.removeAt(index);
      _message = null;
      notifyListeners();
    } catch (_) {
      _message = previewInCallActionFailureMessage;
      notifyListeners();
    }
  }
}
