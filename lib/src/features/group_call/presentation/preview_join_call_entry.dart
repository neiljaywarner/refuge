import 'package:flutter/material.dart';

import '../../../core/presentation/async_action_button.dart';
import '../data/stream_video_config.dart';
import '../domain/group_call_room.dart';
import '../domain/preview_in_call.dart';
import '../domain/preview_join_call.dart';
import 'preview_in_call_screen.dart';

typedef PreviewJoinCallAction = Future<void> Function(PreviewJoinRequest request);

/// Preview-only Join call entry for a signed-in member (#876).
///
/// Visible only when [previewEnabled] is true and [config] is configured.
/// Production and default builds keep [previewEnabled] false, so this paints
/// nothing. A missing key shows a calm unavailable line, or hides when
/// [hideWhenUnconfigured] is true. Join work goes through [onJoin] so tests
/// never need a live Stream SDK call.
///
/// [compact] keeps home to one Join call action. The optional link field lives
/// on the join sheet so a credential-bearing page URL is never painted here.
class PreviewJoinCallEntry extends StatelessWidget {
  const PreviewJoinCallEntry({
    super.key,
    required this.previewEnabled,
    required this.signedIn,
    required this.config,
    required this.onJoin,
    this.onOpenPreviewLink,
    this.initialPreviewLink = '',
    this.initialCallId = GroupCallRoom.defaultId,
    this.hideWhenUnconfigured = false,
    this.compact = false,
    this.inCallSessionFor,
  });

  final bool previewEnabled;
  final bool signedIn;
  final StreamVideoConfig config;
  final PreviewJoinCallAction onJoin;

  /// Optional shareable-link opener. Defaults to the same join sheet.
  final PreviewJoinCallAction? onOpenPreviewLink;

  final String initialPreviewLink;

  /// Room name only. Never a full page URL or invite token.
  final String initialCallId;

  /// Home can hide the unavailable line so a missing dart-define stays quiet.
  final bool hideWhenUnconfigured;

  /// When true, home shows a short banner. Link input stays on the sheet.
  final bool compact;

  /// When set, a successful join opens the in-call screen with the binding for
  /// that join request. Tests inject a fake so join never needs a live Stream
  /// SDK call.
  final PreviewInCallBinder? inCallSessionFor;

  @override
  Widget build(BuildContext context) {
    final surface = previewJoinCallSurface(
      previewEnabled: previewEnabled,
      signedIn: signedIn,
      config: config,
      hideWhenUnconfigured: hideWhenUnconfigured,
    );
    return switch (surface) {
      PreviewJoinCallSurface.hidden => const SizedBox.shrink(),
      PreviewJoinCallSurface.unavailable => const _PreviewJoinCallUnavailable(),
      PreviewJoinCallSurface.ready => _PreviewJoinCallReady(
        onJoin: onJoin,
        onOpenPreviewLink: onOpenPreviewLink,
        initialPreviewLink: initialPreviewLink,
        initialCallId: initialCallId,
        compact: compact,
        inCallSessionFor: inCallSessionFor,
      ),
    };
  }
}

class _PreviewJoinCallUnavailable extends StatelessWidget {
  const _PreviewJoinCallUnavailable();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      identifier: 'preview_join_call_unavailable',
      child: Material(
        key: const Key('preview_join_call_unavailable'),
        color: theme.colorScheme.surfaceContainerHighest,
        child: Padding(
          padding: const .symmetric(horizontal: 16, vertical: 12),
          child: Text(previewJoinCallUnavailableMessage, style: theme.textTheme.bodyMedium),
        ),
      ),
    );
  }
}

class _JoinCallButton extends StatelessWidget {
  const _JoinCallButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'preview_join_call_button',
    button: true,
    label: 'Join call',
    hint: 'Opens the pre-join sheet. Microphone and camera start off.',
    child: Tooltip(
      message: 'Join call',
      child: FilledButton(
        key: const Key('preview_join_call_button'),
        onPressed: onPressed,
        child: const Text('Join call'),
      ),
    ),
  );
}

class _PreviewJoinCallReady extends StatefulWidget {
  const _PreviewJoinCallReady({
    required this.onJoin,
    required this.initialPreviewLink,
    required this.initialCallId,
    required this.compact,
    this.onOpenPreviewLink,
    this.inCallSessionFor,
  });

  final PreviewJoinCallAction onJoin;
  final PreviewJoinCallAction? onOpenPreviewLink;
  final String initialPreviewLink;
  final String initialCallId;
  final bool compact;
  final PreviewInCallBinder? inCallSessionFor;

  @override
  State<_PreviewJoinCallReady> createState() => _PreviewJoinCallReadyState();
}

// Legacy State kept until a HookWidget retrofit. One text controller.
// ignore: belong_lints/prefer_hook_widget
class _PreviewJoinCallReadyState extends State<_PreviewJoinCallReady> {
  late final TextEditingController _link = TextEditingController(text: widget.initialPreviewLink);

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _openJoinSheet({String? previewLink}) {
    final link = (previewLink ?? _link.text).trim();
    return showPreviewJoinCallSheet(
      context: context,
      onJoin: widget.onJoin,
      previewLink: link.isEmpty ? null : link,
      initialCallId: widget.initialCallId,
      inCallSessionFor: widget.inCallSessionFor,
    );
  }

  Future<void> _openPreviewLink() async {
    final link = _link.text.trim();
    final request = PreviewJoinRequest(
      callId: previewCallIdFromLink(link.isEmpty ? widget.initialCallId : link),
      previewLink: link.isEmpty ? null : link,
    ).withCalmDefaults;
    final opener = widget.onOpenPreviewLink;
    if (opener != null) {
      await opener(request);
      return;
    }
    await _openJoinSheet(previewLink: link);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.45;
    return Material(
      key: const Key('preview_join_call_entry'),
      color: theme.colorScheme.secondaryContainer,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          padding: const .symmetric(horizontal: 16, vertical: 12),
          child: widget.compact
              ? Column(
                  mainAxisSize: .min,
                  crossAxisAlignment: .stretch,
                  children: [
                    Align(
                      alignment: .centerLeft,
                      child: _JoinCallButton(onPressed: _openJoinSheet),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Preview group call. You start muted, with your camera off.',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ],
                )
              : Column(
                  mainAxisSize: .min,
                  crossAxisAlignment: .stretch,
                  children: [
                    Text(
                      'Preview group call. You start muted, with your camera off.',
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: .centerLeft,
                      child: _JoinCallButton(onPressed: _openJoinSheet),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('preview_join_call_link_field'),
                      controller: _link,
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(
                        labelText: 'Preview call link',
                        helperText: 'Optional. Paste a link to open the same join step.',
                      ),
                      onSubmitted: (_) => _openPreviewLink(),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: .centerLeft,
                      child: TextButton(
                        key: const Key('preview_join_call_open_link_button'),
                        onPressed: _openPreviewLink,
                        child: const Text('Open preview link'),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Zoom-familiar pre-join sheet. Join starts muted with the camera off.
Future<void> showPreviewJoinCallSheet({
  required BuildContext context,
  required PreviewJoinCallAction onJoin,
  String? previewLink,
  String initialCallId = GroupCallRoom.defaultId,
  PreviewInCallBinder? inCallSessionFor,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) => PreviewJoinCallSheet(
    onJoin: onJoin,
    previewLink: previewLink,
    initialCallId: initialCallId,
    inCallSessionFor: inCallSessionFor,
  ),
);

class PreviewJoinCallSheet extends StatefulWidget {
  const PreviewJoinCallSheet({
    super.key,
    required this.onJoin,
    this.previewLink,
    this.initialCallId = GroupCallRoom.defaultId,
    this.inCallSessionFor,
  });

  final PreviewJoinCallAction onJoin;
  final String? previewLink;
  final String initialCallId;
  final PreviewInCallBinder? inCallSessionFor;

  @override
  State<PreviewJoinCallSheet> createState() => _PreviewJoinCallSheetState();
}

// Legacy State kept until a HookWidget retrofit. Controller plus a message field.
// ignore: belong_lints/prefer_hook_widget
class _PreviewJoinCallSheetState extends State<PreviewJoinCallSheet> {
  late final TextEditingController _link = TextEditingController(text: widget.previewLink ?? '');
  String? _message;
  bool _joining = false;
  bool _dismissRequested = false;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  PreviewJoinRequest get _request {
    final link = _link.text.trim();
    return PreviewJoinRequest(
      callId: previewCallIdFromLink(link.isEmpty ? widget.initialCallId : link),
      previewLink: link.isEmpty ? null : link,
    ).withCalmDefaults;
  }

  Future<void> _join() async {
    setState(() {
      _message = null;
      _joining = true;
    });
    try {
      final request = _request;
      await widget.onJoin(request);
      if (!mounted || _dismissRequested) return;
      final navigator = Navigator.of(context);
      final binder = widget.inCallSessionFor;
      PreviewInCallBinding? binding;
      try {
        binding = binder?.call(request);
      } catch (_) {
        if (!mounted || _dismissRequested) return;
        setState(() => _message = previewJoinCallFailureMessage);
        return;
      }
      if (mounted) setState(() => _joining = false);
      if (!mounted || _dismissRequested) return;
      navigator.pop();
      if (_dismissRequested || !navigator.mounted) return;
      if (binding == null) return;
      await openPreviewInCallScreen(
        context: navigator.context,
        session: binding.session,
        isHost: binding.isHost,
        request: request,
        participants: binding.participants,
      );
    } catch (_) {
      if (!mounted || _dismissRequested) return;
      setState(() => _message = previewJoinCallFailureMessage);
    } finally {
      if (mounted && _joining) setState(() => _joining = false);
    }
  }

  void _cancel() {
    if (_joining) return;
    _dismissRequested = true;
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.9;
    return PopScope(
      canPop: !_joining,
      child: Semantics(
        identifier: 'preview_join_call_sheet',
        label: 'Join call',
        hint: 'Pre-join preview. Cancel leaves without starting a live call.',
        child: Padding(
          key: const Key('preview_join_call_sheet'),
          padding: .fromLTRB(24, 20, 24, 24 + bottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: .min,
                crossAxisAlignment: .stretch,
                children: [
                  Text('Join call', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 12),
                  Text(
                    'You start muted, with your camera off. Turn them on when you are ready.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 12),
                  Semantics(
                    identifier: 'preview_join_call_muted_status',
                    child: Text(
                      'Microphone off',
                      key: const Key('preview_join_call_muted_status'),
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  Semantics(
                    identifier: 'preview_join_call_camera_status',
                    child: Text(
                      'Camera off',
                      key: const Key('preview_join_call_camera_status'),
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Semantics(
                    identifier: 'preview_join_call_sheet_link_field',
                    textField: true,
                    label: 'Preview call link',
                    hint: 'Optional. Paste a room name or preview link.',
                    child: TextField(
                      key: const Key('preview_join_call_sheet_link_field'),
                      controller: _link,
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(
                        labelText: 'Preview call link',
                        helperText: 'Optional. Paste a room name or preview link.',
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Semantics(
                    identifier: 'preview_join_call_confirm_button',
                    button: true,
                    label: 'Join call',
                    hint: 'Starts the preview join. Parity flows cancel instead.',
                    child: AsyncActionButton(
                      key: const Key('preview_join_call_confirm_button'),
                      busyLabel: 'Joining call',
                      isBusy: _joining,
                      onPressed: _joining ? null : _join,
                      child: const Text('Join call'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Semantics(
                    identifier: 'preview_join_call_cancel_button',
                    button: true,
                    label: 'Cancel',
                    hint: 'Closes the pre-join sheet without joining',
                    child: Tooltip(
                      message: 'Cancel',
                      child: TextButton(
                        key: const Key('preview_join_call_cancel_button'),
                        onPressed: _joining ? null : _cancel,
                        child: const Text('Cancel'),
                      ),
                    ),
                  ),
                  if (_message != null) ...[
                    const SizedBox(height: 16),
                    Text(_message!, style: theme.textTheme.bodyMedium),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
