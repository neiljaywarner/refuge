// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../data/mux_qa_config.dart';
import '../data/mux_video_service.dart';
import '../domain/mux_playback_id.dart';

/// Standalone QA screen for belong-beta Mux playback (placeholder until live).
class BelongQaMuxScreen extends StatelessWidget {
  const BelongQaMuxScreen({
    super.key,
    this.playbackId = MuxPlaybackId.belongBetaPlaceholder,
    this.videoService = const PlaceholderMuxVideoService(),
  });

  final MuxPlaybackId playbackId;
  final MuxVideoService videoService;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      key: const Key('belong_qa_mux_screen'),
      appBar: AppBar(title: const Text('Belong QA video')),
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                BelongQaMuxTargets.channelLabel,
                key: const Key('belong_beta_channel_label'),
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(BelongQaMuxTargets.hostingUrl, style: theme.textTheme.bodyMedium),
              const SizedBox(height: 24),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 180),
                child: DecoratedBox(
                  key: const Key('belong_beta_video_placeholder'),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: theme.dividerColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.play_circle_outline, size: 72, color: theme.colorScheme.primary),
                        const SizedBox(height: 12),
                        Text(
                          'belong-beta video placeholder',
                          style: theme.textTheme.titleMedium,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          playbackId.value,
                          key: const Key('mux_playback_id_label'),
                          style: theme.textTheme.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(videoService.runtimeType.toString(), style: theme.textTheme.labelSmall),
            ],
          ),
        ),
      ),
    );
  }
}
