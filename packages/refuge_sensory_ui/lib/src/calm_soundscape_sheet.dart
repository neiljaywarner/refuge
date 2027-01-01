import 'package:flutter/material.dart';

import 'sensory_soundscape.dart';

/// Modal bottom sheet providing calm ambient soundscapes and brown noise generator.
class CalmSoundscapeSheet extends StatelessWidget {
  const CalmSoundscapeSheet({
    super.key,
    required this.activeSoundscape,
    required this.isPlaying,
    required this.volume,
    required this.onSelectSoundscape,
    required this.onVolumeChanged,
    required this.onSleepTimerChanged,
    required this.onTogglePlay,
    this.sleepTimerMinutes,
    this.soundscapes = SensorySoundscape.curatedSoundscapes,
    this.title = 'Calm Sensory Soundscapes',
    this.subtitle = 'Gentle auditory masking for focus and regulation.',
    this.closeTooltip = 'Close soundscapes',
    this.sleepTimerLabel = 'Sleep / Calm Timer',
    this.continuousTimerLabel = 'Continuous',
    this.pauseLabel = 'Pause Soundscape',
    this.playFallbackTitle = 'Soundscape',
    this.onClose,
  });

  /// Currently selected soundscape (null if none selected).
  final SensorySoundscape? activeSoundscape;

  /// Whether audio is actively playing.
  final bool isPlaying;

  /// Output volume clamped between 0.0 and 1.0.
  final double volume;

  /// Selected sleep timer duration in minutes (null if continuous).
  final int? sleepTimerMinutes;

  /// Soundscapes rendered as selectable cards. Defaults to Belong 1.0 curated textures.
  final List<SensorySoundscape> soundscapes;

  /// Called when a soundscape card is tapped.
  final ValueChanged<SensorySoundscape> onSelectSoundscape;

  /// Called when the volume slider changes.
  final ValueChanged<double> onVolumeChanged;

  /// Called when a sleep timer chip is selected (`null` means continuous).
  final ValueChanged<int?> onSleepTimerChanged;

  /// Called when the master play / pause button is pressed.
  final VoidCallback onTogglePlay;

  /// Optional close handler. Defaults to popping the current route.
  final VoidCallback? onClose;

  /// Header title. Belong 1.0 default: `Calm Sensory Soundscapes`.
  final String title;

  /// Header subtitle. Belong 1.0 default: `Gentle auditory masking for focus and regulation.`
  final String subtitle;

  /// Close button tooltip.
  final String closeTooltip;

  /// Sleep timer section label.
  final String sleepTimerLabel;

  /// Continuous timer chip label.
  final String continuousTimerLabel;

  /// Master button label while a soundscape is playing.
  final String pauseLabel;

  /// Fallback title used in the play label when no soundscape is selected.
  final String playFallbackTitle;

  /// Belong 1.0 sage accent used for selected cards and playback chrome.
  static const Color accentColor = Color(0xFF2E6B56);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: const .vertical(top: .circular(24)),
      ),
      padding: .only(
        top: 20,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewPadding.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .start,
          children: [
            // Drag handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.onSurfaceVariant.withAlpha(76),
                  borderRadius: .circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Header Row
            Row(
              children: [
                Container(
                  padding: const .all(10),
                  decoration: BoxDecoration(
                    color: accentColor.withAlpha(30),
                    shape: BoxShape.circle,
                  ),
                  child: const Text('🎧', style: TextStyle(fontSize: 22)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const Key('close_soundscape_sheet_button'),
                  icon: const Icon(Icons.close_rounded),
                  tooltip: closeTooltip,
                  onPressed: onClose ?? () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Soundscape Cards
            ...soundscapes.map((soundscape) {
              final isSelected = activeSoundscape?.id == soundscape.id;
              final isPlayingThis = isSelected && isPlaying;

              return Padding(
                padding: const .only(bottom: 10),
                child: InkWell(
                  key: Key('soundscape_card_${soundscape.id}'),
                  borderRadius: .circular(16),
                  onTap: () => onSelectSoundscape(soundscape),
                  child: Container(
                    padding: const .symmetric(horizontal: 16, vertical: 14),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? accentColor.withAlpha(25)
                          : theme.colorScheme.surfaceContainerHighest.withAlpha(128),
                      borderRadius: .circular(16),
                      border: Border.all(
                        color: isSelected ? accentColor : Colors.transparent,
                        width: 1.5,
                      ),
                    ),
                    child: Row(
                      children: [
                        Text(soundscape.iconEmoji, style: const TextStyle(fontSize: 24)),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: .start,
                            children: [
                              Text(
                                soundscape.title,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: isSelected ? accentColor : null,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                soundscape.description,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isPlayingThis)
                          const Padding(
                            padding: .only(left: 8),
                            child: Icon(Icons.graphic_eq_rounded, color: accentColor, size: 20),
                          )
                        else if (isSelected)
                          const Padding(
                            padding: .only(left: 8),
                            child: Icon(Icons.check_circle_rounded, color: accentColor, size: 20),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            }),

            const SizedBox(height: 12),

            // Controls Divider
            const Divider(),
            const SizedBox(height: 12),

            // Volume Control
            Row(
              children: [
                const Icon(Icons.volume_down_rounded, size: 20),
                Expanded(
                  child: Slider(
                    key: const Key('soundscape_volume_slider'),
                    value: volume,
                    min: 0.0,
                    max: 1.0,
                    activeColor: accentColor,
                    onChanged: onVolumeChanged,
                  ),
                ),
                Text(
                  '${(volume * 100).toInt()}%',
                  style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Sleep Timer Row
            Text(
              sleepTimerLabel,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  key: const Key('timer_chip_off'),
                  label: Text(continuousTimerLabel),
                  selected: sleepTimerMinutes == null,
                  onSelected: (selected) {
                    if (selected) onSleepTimerChanged(null);
                  },
                ),
                ChoiceChip(
                  key: const Key('timer_chip_15'),
                  label: const Text('15 min'),
                  selected: sleepTimerMinutes == 15,
                  onSelected: (selected) {
                    if (selected) onSleepTimerChanged(15);
                  },
                ),
                ChoiceChip(
                  key: const Key('timer_chip_30'),
                  label: const Text('30 min'),
                  selected: sleepTimerMinutes == 30,
                  onSelected: (selected) {
                    if (selected) onSleepTimerChanged(30);
                  },
                ),
                ChoiceChip(
                  key: const Key('timer_chip_60'),
                  label: const Text('60 min'),
                  selected: sleepTimerMinutes == 60,
                  onSelected: (selected) {
                    if (selected) onSleepTimerChanged(60);
                  },
                ),
              ],
            ),

            const SizedBox(height: 20),

            // Play / Pause Master Button
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                key: const Key('toggle_soundscape_playback_button'),
                style: FilledButton.styleFrom(
                  backgroundColor: accentColor,
                  shape: RoundedRectangleBorder(borderRadius: .circular(14)),
                ),
                onPressed: onTogglePlay,
                icon: Icon(isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                label: Text(
                  isPlaying ? pauseLabel : 'Play ${activeSoundscape?.title ?? playFallbackTitle}',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
