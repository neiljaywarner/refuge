# refuge_spaces_ui

Reusable community spaces directory UI extracted from Belong 1.0. The package renders grouped space rows, coming-soon and pending badges, external-link and install-guide affordances, and an optional muted-notifications tile. It has no Firebase, Appwrite, Serverpod, or PowerSync coupling.

Default copy matches the original Belong 1.0 directory so a thin app wrapper can keep the same layout, typography, spacing, badges, and behavior. Header, subtitle, and empty-state strings stay empty by default because Belong 1.0 does not show those chrome pieces.

## Install

Add a path dependency from the host app:

```yaml
dependencies:
  refuge_spaces_ui:
    path: packages/refuge_spaces_ui
```

## Usage

```dart
import 'package:refuge_spaces_ui/refuge_spaces_ui.dart';

SpacesDirectoryView(
  selectedSpaceSlug: 'general',
  onSelectSpaceItem: (_) {},
  copy: const SpacesUiCopy(
    directoryHeader: 'Community Spaces',
    directorySubtitle: 'Pick a room and join at your own pace.',
    emptyStateTitle: 'No spaces listed yet',
    emptyStateBody: 'Check back later for community rooms.',
  ),
  sections: const [
    SpaceSection(
      heading: 'WELCOME',
      items: [
        SpaceItem(
          slug: 'start_here',
          title: 'Start Here',
          emoji: '👋',
          subtitle: 'Say hello at your own pace',
        ),
        SpaceItem(
          slug: 'general',
          title: 'General Chat',
          emoji: '💬',
          subtitle: 'Everyday community conversation',
        ),
      ],
    ),
  ],
);
```

Override `SpacesUiCopy` for tenant-specific header, subtitle, empty-state, badge, and muted-notification labels. Pass `sections` from the host app. Handle external links and install guides with `onOpenExternalLink` and `onOpenInstallGuide`.

## Tests

```bash
flutter test
```
