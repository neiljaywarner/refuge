import 'package:flutter/material.dart';

import '../../../core/presentation/async_action_button.dart';
import '../domain/preview_in_call.dart';

/// Mute, camera, leave, and host actions for a preview in-call screen (#877).
///
/// Visible labels sit on the buttons themselves so screen readers hear the
/// same words. Host actions are omitted when [PreviewInCallController.isHost]
/// is false. Confirmation dialogs run before end-call or remove.
class PreviewInCallControls extends StatelessWidget {
  const PreviewInCallControls({
    super.key,
    required this.controller,
    this.onConfirmEndCall,
    this.onConfirmRemoveParticipant,
  });

  final PreviewInCallController controller;

  /// Optional hook after the host confirms ending the call. Defaults to
  /// [PreviewInCallController.endCallForEveryone].
  final Future<void> Function()? onConfirmEndCall;

  /// Optional hook after the host confirms removing [participantId]. Defaults
  /// to [PreviewInCallController.removeParticipant].
  final Future<void> Function(String participantId)? onConfirmRemoveParticipant;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final enabled = controller.isConnected;
      final mediaEnabled = enabled && !controller.isMediaBusy;
      return Material(
        key: const Key('preview_in_call_controls'),
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Padding(
          padding: const .symmetric(horizontal: 12, vertical: 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: .center,
            children: [
              _LabeledCallButton(
                key: const Key('preview_in_call_mute_button'),
                label: controller.microphoneLabel,
                icon: controller.isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                onPressed: mediaEnabled ? controller.toggleMute : null,
              ),
              _LabeledCallButton(
                key: const Key('preview_in_call_camera_button'),
                label: controller.cameraLabel,
                icon: controller.isCameraOn ? Icons.videocam_rounded : Icons.videocam_off_rounded,
                onPressed: mediaEnabled ? controller.toggleCamera : null,
              ),
              if (controller.isHost) ...[
                _LabeledCallButton(
                  key: const Key('preview_in_call_remove_button'),
                  label: 'Remove someone',
                  icon: Icons.person_remove_alt_1_rounded,
                  onPressed: enabled ? () => _removeSomeone(context) : null,
                ),
                _LabeledCallButton(
                  key: const Key('preview_in_call_end_button'),
                  label: 'End call for everyone',
                  icon: Icons.stop_circle_outlined,
                  onPressed: enabled ? () => _endForEveryone(context) : null,
                ),
              ],
              Semantics(
                identifier: 'preview_in_call_leave_button',
                button: true,
                label: 'Leave call',
                hint: 'Leaves this preview call only',
                excludeSemantics: true,
                child: AsyncActionButton(
                  key: const Key('preview_in_call_leave_button'),
                  busyLabel: 'Leaving call',
                  isBusy: controller.isLeaving,
                  onPressed: controller.hasLeft ? null : controller.leave,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.red,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.call_end_rounded),
                  child: const Text('Leave call'),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Future<void> _endForEveryone(BuildContext context) async {
    final confirmed = await _confirm(
      context,
      title: 'End the call for everyone?',
      body: 'People still in the room will be disconnected.',
      action: 'End call',
      confirmKey: const Key('preview_in_call_end_confirm_button'),
    );
    if (!confirmed || !context.mounted) return;
    final hook = onConfirmEndCall;
    if (hook != null) {
      await hook();
      return;
    }
    await controller.endCallForEveryone();
  }

  Future<void> _removeSomeone(BuildContext context) async {
    final others = controller.participants;
    if (others.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('No one else is in the call.')));
      return;
    }
    final selected = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        key: const Key('preview_in_call_remove_picker'),
        title: const Text('Remove someone'),
        children: [
          for (final person in others)
            SimpleDialogOption(
              key: Key('preview_in_call_remove_option_${person.id}'),
              onPressed: () => Navigator.pop(context, person.id),
              child: Text(person.displayName),
            ),
        ],
      ),
    );
    if (selected == null || !context.mounted) return;
    final confirmed = await _confirm(
      context,
      title: 'Remove this person?',
      body: 'They leave this call. They can join again with the call name.',
      action: 'Remove',
      confirmKey: const Key('preview_in_call_remove_confirm_button'),
    );
    if (!confirmed || !context.mounted) return;
    final hook = onConfirmRemoveParticipant;
    if (hook != null) {
      await hook(selected);
      return;
    }
    await controller.removeParticipant(selected);
  }

  Future<bool> _confirm(
    BuildContext context, {
    required String title,
    required String body,
    required String action,
    required Key confirmKey,
  }) async {
    final answer = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            key: const Key('preview_in_call_confirm_cancel_button'),
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: confirmKey,
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return answer ?? false;
  }
}

class _LabeledCallButton extends StatelessWidget {
  const _LabeledCallButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final identifier = switch (key) {
      ValueKey<String>(:final value) => value,
      _ => label,
    };
    return Semantics(
      identifier: identifier,
      button: true,
      label: label,
      hint: 'Preview call control. Parity flows leave without staying in a live call.',
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: FilledButton.tonalIcon(onPressed: onPressed, icon: Icon(icon), label: Text(label)),
      ),
    );
  }
}
