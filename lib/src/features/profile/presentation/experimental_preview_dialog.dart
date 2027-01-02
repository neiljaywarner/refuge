import 'package:flutter/material.dart';
import 'package:refuge_welcome_ui/refuge_welcome_ui.dart' as welcome_ui;

import '../../group_call/data/stream_video_preview_config.dart';

export 'package:refuge_welcome_ui/refuge_welcome_ui.dart'
    show ExperimentalPreviewEntry, experimentalPreviewEntries;

/// Explains which preview features just turned on, where to find them,
/// and how to send feedback or turn them off.
class ExperimentalPreviewDialog extends StatelessWidget {
  const ExperimentalPreviewDialog({super.key, required this.entries});

  final List<welcome_ui.ExperimentalPreviewEntry> entries;

  static Future<void> show(BuildContext context) => showDialog<void>(
    context: context,
    builder: (_) => ExperimentalPreviewDialog(
      entries: welcome_ui.experimentalPreviewEntries(videoCalls: streamVideoPreviewEnabled),
    ),
  );

  @override
  Widget build(BuildContext context) => welcome_ui.ExperimentalPreviewDialog(entries: entries);
}
