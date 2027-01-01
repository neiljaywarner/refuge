# refuge_about_ui

Belong 1.0 About dialog and build-stamp widgets, extracted so any Refuge tenant
can reuse the same layout.

The package defaults match Belong 1.0 copy, spacing, and interaction. A host app
passes tenant strings, logo, build metadata, and optional actions. There is no
backend or auth coupling.

## Use

```dart
import 'package:refuge_about_ui/refuge_about_ui.dart';

showAboutRefugeDialog(
  context,
  primaryColor: Colors.teal,
  isContrast: false,
);
```

Override tenant fields on [AboutDialogCopy]:

```dart
showAboutRefugeDialog(
  context,
  primaryColor: Colors.teal,
  isContrast: false,
  copy: const AboutDialogCopy(
    communityName: 'Example Community',
    actionLabel: 'About Example',
    subtitle: 'example.com',
    aboutHeading: 'About Example Community:',
  ),
  buildIdentity: const AboutBuildIdentity(
    gitCommitSha: '0123456789abcdef0123456789abcdef01234567',
    commitUrlPrefix: 'https://example.com/commit/',
  ),
);
```

## Belong 1.0 defaults

- Title: `Belong on the Spectrum`, with `vX.Y.Z+N` when the package version is known
- Subtitle: `belongonthespectrum.com • Partnered with DFW Church`
- Build stamp: version, git commit, build time, optional release / commit URL / source
- Sensory palettes, font scaling, GIPHY credit, and in-app Vote & Feedback help copy

## Tests

```bash
flutter test
```
