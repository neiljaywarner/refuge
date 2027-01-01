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
Custom destination ids use `RefugeBottomNavBar`, which selects and reports
taps by string id.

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

A tenant can use `RefugeBottomNavBar` with its own destinations. Selection
and taps use string ids. When those tabs would shrink below 48dp on a narrow
bar, the row scrolls and each tab stays at least 48dp wide. The Belong 1.0
four-tab layout stays equal-width.
