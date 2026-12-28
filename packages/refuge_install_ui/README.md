# refuge_install_ui

Reusable phone and PWA install guide UI extracted from Belong 1.0. The package
renders the Android open-beta steps, pending store rows, and home-screen website
instructions. It has no Firebase, Appwrite, Serverpod, or PowerSync coupling.

Default copy and links match the original Belong 1.0 install guide so a thin app
wrapper can keep the same layout, typography, spacing, icons, and behavior.

## Install

Add a path dependency from the host app:

```yaml
dependencies:
  refuge_install_ui:
    path: packages/refuge_install_ui
```

## Usage

```dart
import 'package:refuge_install_ui/refuge_install_ui.dart';

PhoneInstallGuideView(
  focus: PhoneInstallFocus.android,
  copy: const PhoneInstallCopy(
    appBarTitle: 'Get the community app on your phone',
    summaryBody:
        'The community already works in the browser. The Android phone app is the nicer everyday choice.',
  ),
  links: const PhoneInstallLinkSet(
    webApp: 'https://community.example',
    androidBeta: 'https://example.com/android-beta',
    androidBetaSignup: 'https://example.com/android-beta-signup',
  ),
);
```

Override `PhoneInstallCopy` for tenant-specific header, summary, and install-step
text. Override `PhoneInstallLinkSet` for tenant web, beta, and help URLs.

## Tests

```bash
flutter test
```
