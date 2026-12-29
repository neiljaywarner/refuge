import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_sensory_ui/refuge_sensory_ui.dart' as sensory_ui;

import '../../../core/presentation/system_insets.dart';
import '../application/sensory_soundscape_service.dart';

/// Modal bottom sheet providing calm ambient soundscapes and brown noise generator.
class CalmSoundscapeSheet extends HookConsumerWidget {
  const CalmSoundscapeSheet({super.key});

  /// Helper to display this modal bottom sheet with safe padding.
  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (context) => const SystemBottomInset(child: CalmSoundscapeSheet()),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final soundscapeState = ref.watch(sensorySoundscapeNotifierProvider);
    final notifier = ref.read(sensorySoundscapeNotifierProvider.notifier);

    return sensory_ui.CalmSoundscapeSheet(
      activeSoundscape: soundscapeState.activeSoundscape,
      isPlaying: soundscapeState.isPlaying,
      volume: soundscapeState.volume,
      sleepTimerMinutes: soundscapeState.sleepTimerMinutes,
      onSelectSoundscape: notifier.selectSoundscape,
      onVolumeChanged: notifier.setVolume,
      onSleepTimerChanged: notifier.setSleepTimer,
      onTogglePlay: notifier.togglePlay,
    );
  }
}
