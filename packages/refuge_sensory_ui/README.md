# refuge_sensory_ui

Unchanged Belong 1.0 sensory theme domain models and calm soundscape sheet.

This package is a thin, Forgejo-ready extract of:

- `SensoryMode`, `SensoryFontScale`, and `composeSystemAndSensoryScaler`
- `SensorySoundscape` / `SoundscapeCategory` curated calm textures
- `CalmSoundscapeSheet` presentation (layout, copy, keys, and playback controls)

The sheet is a pure Flutter widget. Host apps supply playback state and callbacks. Belong 1.0 strings and the curated soundscape list are the defaults, so a tenant can wrap the sheet without changing the original appearance.

## Usage

```dart
import 'package:refuge_sensory_ui/refuge_sensory_ui.dart';

CalmSoundscapeSheet(
  activeSoundscape: SensorySoundscape.curatedSoundscapes.first,
  isPlaying: false,
  volume: 0.35,
  sleepTimerMinutes: null,
  onSelectSoundscape: (_) {},
  onVolumeChanged: (_) {},
  onSleepTimerChanged: (_) {},
  onTogglePlay: () {},
);
```

Override tenant-facing copy when needed:

```dart
CalmSoundscapeSheet(
  title: 'Quiet Sounds',
  subtitle: 'Soft masking audio for focus.',
  activeSoundscape: SensorySoundscape.curatedSoundscapes.first,
  isPlaying: false,
  volume: 0.35,
  onSelectSoundscape: (_) {},
  onVolumeChanged: (_) {},
  onSleepTimerChanged: (_) {},
  onTogglePlay: () {},
);
```

## Tests

```bash
flutter test
```
