# refuge_navigation_ui

Belong 1.0 adaptive bottom navigation and large-font home layout, extracted
unchanged so any Refuge tenant can reuse the same chrome.

The widgets keep the original keys, semantics identifiers, labels, icons,
breakpoints, touch targets, and contrast styling. Tenant-specific copy and
destinations are constructor parameters with Belong 1.0 defaults.

This package depends only on the Flutter SDK. Unread counts, sign-in state,
space filters, and the post composer stay in the host app.

## Belong 1.0 defaults

`BelongBottomNavBar` renders four tabs: Home, Notifications, Messages, Search.
Pass `unreadNotificationsCount` from the host. Guest mode should pass `0`.

`LargeFontHomeDrawer` is the large-text home menu. Pass a `spaceNavigation`
widget for the open room's filters. `showVote` hides Vote & Feedback when a
tenant has no voting entry.

`showLargeFontComposer` opens a full-screen composer route. Pass the host
composer as `composer`.

Large-font layout starts above text scale `1.3` (`kLargeFontHomeLayoutThreshold`).

## Usage

```dart
import 'package:refuge_navigation_ui/refuge_navigation_ui.dart';

BelongBottomNavBar(
  currentTab: BelongBottomTab.home,
  isContrast: false,
  unreadNotificationsCount: 0,
  onSelectTab: (tab) {},
);
```

A tenant can pass `destinations` to replace the Belong 1.0 tab set while
keeping the same bar layout, contrast colors, and 48dp tap targets.
