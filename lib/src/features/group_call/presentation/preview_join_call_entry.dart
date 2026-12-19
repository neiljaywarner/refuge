import 'package:flutter/material.dart';

import '../../../core/presentation/async_action_button.dart';
import '../data/stream_video_config.dart';
import '../domain/preview_join_call.dart';

typedef PreviewJoinCallAction = Future<void> Function(PreviewJoinRequest request);

/// Preview-only Join call entry for a signed-in member (#876).
///
/// Visible only when [previewEnabled] is true and [config] is configured.
/// Production and default builds keep [previewEnabled] false, so this paints
/// nothing. A missing key shows a calm unavailable line, or hides when
/// [hideWhenUnconfigured] is true. Join work goes through [onJoin] so tests
/// never need a live Stream SDK call.
class PreviewJoinCallEntry extends StatelessWidget {
  const PreviewJoinCallEntry({
    super.key,
    required this.previewEnabled,
    required this.signedIn,
    required this.config,
    required this.onJoin,
    this.onOpenPreviewLink,
    this.initialPreviewLink = '',
    this.hideWhenUnconfigured = false,
  });

  final bool previewEnabled;
  final bool signedIn;
  final StreamVideoConfig config;
  final PreviewJoinCallAction onJoin;

  /// Optional shareable-link opener. Defaults to the same join sheet.
  final PreviewJoinCallAction? onOpenPreviewLink;

  final String initialPreviewLink;

  /// Home can hide the unavailable line so a missing dart-define stays quiet.
  final bool hideWhenUnconfigured;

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
      ),
    };
  }
}

class _PreviewJoinCallUnavailable extends StatelessWidget {
  const _PreviewJoinCallUnavailable();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      key: const Key('preview_join_call_unavailable'),
      color: theme.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const .symmetric(horizontal: 16, vertical: 12),
        child: Text(previewJoinCallUnavailableMessage, style: theme.textTheme.bodyMedium),
      ),
    );
  }
}

class _PreviewJoinCallReady extends StatefulWidget {
  const _PreviewJoinCallReady({
    required this.onJoin,
    required this.initialPreviewLink,
    this.onOpenPreviewLink,
  });

  final PreviewJoinCallAction onJoin;
  final PreviewJoinCallAction? onOpenPreviewLink;
  final String initialPreviewLink;

  @override
  State<_PreviewJoinCallReady> createState() => _PreviewJoinCallReadyState();
}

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
    );
  }

  Future<void> _openPreviewLink() async {
    final link = _link.text.trim();
    final request = PreviewJoinRequest(
      callId: previewCallIdFromLink(link),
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
    return Material(
      key: const Key('preview_join_call_entry'),
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const .symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            Text(
              'Preview group call. You start muted, with your camera off.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            Align(
              alignment: .centerLeft,
              child: FilledButton(
                key: const Key('preview_join_call_button'),
                onPressed: _openJoinSheet,
                child: const Text('Join call'),
              ),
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
    );
  }
}

/// Zoom-familiar pre-join sheet. Join starts muted with the camera off.
Future<void> showPreviewJoinCallSheet({
  required BuildContext context,
  required PreviewJoinCallAction onJoin,
  String? previewLink,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) => PreviewJoinCallSheet(onJoin: onJoin, previewLink: previewLink),
);

class PreviewJoinCallSheet extends StatefulWidget {
  const PreviewJoinCallSheet({super.key, required this.onJoin, this.previewLink});

  final PreviewJoinCallAction onJoin;
  final String? previewLink;

  @override
  State<PreviewJoinCallSheet> createState() => _PreviewJoinCallSheetState();
}

class _PreviewJoinCallSheetState extends State<PreviewJoinCallSheet> {
  String? _message;

  PreviewJoinRequest get _request => PreviewJoinRequest(
    callId: previewCallIdFromLink(widget.previewLink ?? ''),
    previewLink: widget.previewLink,
  ).withCalmDefaults;

  Future<void> _join() async {
    setState(() => _message = null);
    try {
      await widget.onJoin(_request);
      if (mounted) Navigator.of(context).maybePop();
    } catch (_) {
      if (!mounted) return;
      setState(() => _message = previewJoinCallFailureMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      key: const Key('preview_join_call_sheet'),
      padding: .fromLTRB(24, 20, 24, 24 + bottom),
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
          Text(
            'Microphone off',
            key: const Key('preview_join_call_muted_status'),
            style: theme.textTheme.bodyMedium,
          ),
          Text(
            'Camera off',
            key: const Key('preview_join_call_camera_status'),
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 20),
          AsyncActionButton(
            key: const Key('preview_join_call_confirm_button'),
            busyLabel: 'Joining call',
            onPressed: _join,
            child: const Text('Join call'),
          ),
          if (_message != null) ...[
            const SizedBox(height: 16),
            Text(_message!, style: theme.textTheme.bodyMedium),
          ],
        ],
      ),
    );
  }
}
