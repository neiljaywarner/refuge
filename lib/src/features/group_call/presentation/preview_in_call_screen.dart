import 'package:flutter/material.dart';

import '../domain/group_call_room.dart';
import '../domain/preview_in_call.dart';
import '../domain/preview_join_call.dart';
import 'preview_in_call_controls.dart';

/// Preview in-call screen for a ~10-person group call (#877).
///
/// Built from a [PreviewInCallController] so widget tests inject a fake
/// session and never call a live Stream SDK.
class PreviewInCallScreen extends StatefulWidget {
  const PreviewInCallScreen({
    super.key,
    required this.controller,
    this.callId = GroupCallRoom.defaultId,
    this.onLeft,
    this.onConfirmEndCall,
    this.onConfirmRemoveParticipant,
    this.disposeController = false,
  });

  final PreviewInCallController controller;
  final String callId;
  final VoidCallback? onLeft;
  final Future<void> Function()? onConfirmEndCall;
  final Future<void> Function(String participantId)? onConfirmRemoveParticipant;

  /// When true, this screen owns [controller] and disposes it.
  final bool disposeController;

  @override
  State<PreviewInCallScreen> createState() => _PreviewInCallScreenState();
}

/// Owns the in-call controller for one joined route.
///
/// The controller is created in [State.initState] so Navigator rebuilds keep
/// mute, camera, and roster state.
class PreviewJoinedInCallScreen extends StatefulWidget {
  const PreviewJoinedInCallScreen({
    super.key,
    required this.session,
    required this.isHost,
    this.request = const PreviewJoinRequest(),
    this.participants = const [],
    this.onLeft,
    this.onConfirmEndCall,
    this.onConfirmRemoveParticipant,
  });

  final PreviewInCallSession session;
  final bool isHost;
  final PreviewJoinRequest request;
  final List<PreviewInCallParticipant> participants;
  final VoidCallback? onLeft;
  final Future<void> Function()? onConfirmEndCall;
  final Future<void> Function(String participantId)? onConfirmRemoveParticipant;

  @override
  State<PreviewJoinedInCallScreen> createState() => _PreviewJoinedInCallScreenState();
}

class _PreviewJoinedInCallScreenState extends State<PreviewJoinedInCallScreen> {
  late final PreviewInCallController _controller = PreviewInCallController.fromJoin(
    session: widget.session,
    isHost: widget.isHost,
    request: widget.request,
    participants: widget.participants,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PreviewInCallScreen(
    controller: _controller,
    callId: widget.request.withCalmDefaults.callId,
    onLeft: widget.onLeft,
    onConfirmEndCall: widget.onConfirmEndCall,
    onConfirmRemoveParticipant: widget.onConfirmRemoveParticipant,
  );
}

class _PreviewInCallScreenState extends State<PreviewInCallScreen> {
  bool _leftHandled = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onController);
  }

  @override
  void didUpdateWidget(covariant PreviewInCallScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onController);
      widget.controller.addListener(_onController);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onController);
    if (widget.disposeController) widget.controller.dispose();
    super.dispose();
  }

  void _onController() {
    if (!widget.controller.hasLeft || _leftHandled) return;
    _leftHandled = true;
    widget.onLeft?.call();
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) navigator.pop();
  }

  Future<void> _onPopInvoked(bool didPop, Object? result) async {
    if (didPop || widget.controller.hasLeft) return;
    await widget.controller.leave();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        return PopScope(
          canPop: controller.hasLeft,
          onPopInvokedWithResult: _onPopInvoked,
          child: Scaffold(
            key: const Key('preview_in_call_screen'),
            appBar: AppBar(title: Text('Call ${widget.callId}')),
            body: Column(
              crossAxisAlignment: .stretch,
              children: [
                Expanded(
                  child: ListView(
                    padding: const .all(16),
                    children: [
                      Text(
                        controller.hasLeft ? 'You left the call' : 'Connected',
                        key: const Key('preview_in_call_status'),
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        controller.microphoneStatusLabel,
                        key: const Key('preview_in_call_microphone_status'),
                        style: theme.textTheme.bodyLarge,
                      ),
                      Text(
                        controller.cameraStatusLabel,
                        key: const Key('preview_in_call_camera_status'),
                        style: theme.textTheme.bodyLarge,
                      ),
                      if (controller.message != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          controller.message!,
                          key: const Key('preview_in_call_message'),
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                      const SizedBox(height: 16),
                      Text('People in this call', style: theme.textTheme.titleSmall),
                      const SizedBox(height: 8),
                      if (controller.participants.isEmpty)
                        Text(
                          'No one else is in the call yet.',
                          key: const Key('preview_in_call_empty_participants'),
                          style: theme.textTheme.bodyMedium,
                        )
                      else
                        for (final person in controller.participants)
                          ListTile(
                            key: Key('preview_in_call_participant_${person.id}'),
                            title: Text(person.displayName),
                          ),
                    ],
                  ),
                ),
                PreviewInCallControls(
                  controller: controller,
                  onConfirmEndCall: widget.onConfirmEndCall,
                  onConfirmRemoveParticipant: widget.onConfirmRemoveParticipant,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Pushes [PreviewJoinedInCallScreen] after a preview join.
Future<void> openPreviewInCallScreen({
  required BuildContext context,
  required PreviewInCallSession session,
  required bool isHost,
  PreviewJoinRequest request = const PreviewJoinRequest(),
  List<PreviewInCallParticipant> participants = const [],
  VoidCallback? onLeft,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute<void>(
    builder: (context) => PreviewJoinedInCallScreen(
      session: session,
      isHost: isHost,
      request: request,
      participants: participants,
      onLeft: onLeft,
    ),
  ),
);
