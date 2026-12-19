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

  /// Opens the in-call screen after a calm preview join.
  factory PreviewInCallScreen.fromJoin({
    Key? key,
    required PreviewInCallSession session,
    required bool isHost,
    PreviewJoinRequest request = const PreviewJoinRequest(),
    List<PreviewInCallParticipant> participants = const [],
    VoidCallback? onLeft,
    Future<void> Function()? onConfirmEndCall,
    Future<void> Function(String participantId)? onConfirmRemoveParticipant,
  }) => PreviewInCallScreen(
    key: key,
    controller: PreviewInCallController.fromJoin(
      session: session,
      isHost: isHost,
      request: request,
      participants: participants,
    ),
    callId: request.withCalmDefaults.callId,
    onLeft: onLeft,
    onConfirmEndCall: onConfirmEndCall,
    onConfirmRemoveParticipant: onConfirmRemoveParticipant,
    disposeController: true,
  );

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
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      key: const Key('preview_in_call_screen'),
      appBar: AppBar(title: Text('Call ${widget.callId}')),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final controller = widget.controller;
          return Column(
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
          );
        },
      ),
    );
  }
}

/// Pushes [PreviewInCallScreen] after a preview join.
Future<void> openPreviewInCallScreen({
  required BuildContext context,
  required PreviewInCallSession session,
  required bool isHost,
  PreviewJoinRequest request = const PreviewJoinRequest(),
  List<PreviewInCallParticipant> participants = const [],
  VoidCallback? onLeft,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute<void>(
    builder: (context) => PreviewInCallScreen.fromJoin(
      session: session,
      isHost: isHost,
      request: request,
      participants: participants,
      onLeft: onLeft,
    ),
  ),
);
