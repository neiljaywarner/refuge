import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Dark-theme chrome colors used by the Belong 1.0 bottom bar.
abstract final class _NavChrome {
  static const Color controlBorder = Color(0xFF738394);
  static const Color label = Color(0xFFE2E8F0);
}

/// Navigation-bar inset matching Belong 1.0 [SystemInsets.navigationBar].
double _navigationBarInset(MediaQueryData mediaQuery) {
  if (mediaQuery.viewInsets.bottom > 0) {
    return mediaQuery.padding.bottom;
  }
  return math.max(mediaQuery.padding.bottom, mediaQuery.viewPadding.bottom);
}

/// Primary 4-tab Bottom Navigation Bar for **Belong on the Spectrum**
/// (`Home`, `Notifications`, `Messages`, `Search`) vetted in ADR 0005 (#18, #362).
enum BelongBottomTab {
  home('Home', Icons.home_rounded),
  notifications('Notifications', Icons.notifications_none_rounded),
  msgs('Messages', Icons.chat_bubble_outline_rounded),
  search('Search', Icons.search_rounded);

  const BelongBottomTab(this.label, this.icon);
  final String label;
  final IconData icon;

  /// Widget keys keep the enum [name] (`bottom_nav_tab_msgs`). V2 / RefugeSemantics
  /// v1 uses `bottom_nav_tab_messages` for Patrol, Maestro, and web automation.
  String get semanticsIdentifier => switch (this) {
    BelongBottomTab.msgs => 'bottom_nav_tab_messages',
    _ => 'bottom_nav_tab_$name',
  };

  /// Destination used when a tenant keeps the Belong 1.0 tab set.
  RefugeNavDestination get destination => RefugeNavDestination(
    id: name,
    label: label,
    icon: icon,
    semanticsIdentifier: semanticsIdentifier,
    showsUnreadBadge: this == BelongBottomTab.notifications,
  );
}

/// One bottom-bar destination. Belong 1.0 uses [belongBottomNavDestinations].
class RefugeNavDestination {
  const RefugeNavDestination({
    required this.id,
    required this.label,
    required this.icon,
    required this.semanticsIdentifier,
    this.showsUnreadBadge = false,
  });

  /// Stable id used in widget keys (`bottom_nav_tab_$id`).
  final String id;
  final String label;
  final IconData icon;
  final String semanticsIdentifier;

  /// When true, [RefugeBottomNavBar.unreadCount] paints a badge on this item.
  final bool showsUnreadBadge;
}

/// Belong 1.0 destinations in tab order.
const List<RefugeNavDestination> belongBottomNavDestinations = [
  RefugeNavDestination(
    id: 'home',
    label: 'Home',
    icon: Icons.home_rounded,
    semanticsIdentifier: 'bottom_nav_tab_home',
  ),
  RefugeNavDestination(
    id: 'notifications',
    label: 'Notifications',
    icon: Icons.notifications_none_rounded,
    semanticsIdentifier: 'bottom_nav_tab_notifications',
    showsUnreadBadge: true,
  ),
  RefugeNavDestination(
    id: 'msgs',
    label: 'Messages',
    icon: Icons.chat_bubble_outline_rounded,
    semanticsIdentifier: 'bottom_nav_tab_messages',
  ),
  RefugeNavDestination(
    id: 'search',
    label: 'Search',
    icon: Icons.search_rounded,
    semanticsIdentifier: 'bottom_nav_tab_search',
  ),
];

/// Belong 1.0 bottom bar. Selection stays on [BelongBottomTab].
///
/// Custom destination ids belong on [RefugeBottomNavBar], which selects and
/// reports taps by string id.
class BelongBottomNavBar extends StatelessWidget {
  const BelongBottomNavBar({
    super.key,
    required this.currentTab,
    required this.onSelectTab,
    required this.isContrast,
    this.unreadNotificationsCount = 0,
  });

  final BelongBottomTab currentTab;
  final ValueChanged<BelongBottomTab> onSelectTab;
  final bool isContrast;
  final int unreadNotificationsCount;

  @override
  Widget build(BuildContext context) => RefugeBottomNavBar(
    destinations: belongBottomNavDestinations,
    currentDestinationId: currentTab.name,
    onSelectDestination: (id) {
      final tab = BelongBottomTab.values.asNameMap()[id];
      if (tab != null) onSelectTab(tab);
    },
    isContrast: isContrast,
    unreadCount: unreadNotificationsCount,
  );
}

/// Tenant-ready bottom bar with the Belong 1.0 layout and contrast styling.
class RefugeBottomNavBar extends StatelessWidget {
  const RefugeBottomNavBar({
    super.key,
    required this.destinations,
    required this.currentDestinationId,
    required this.onSelectDestination,
    required this.isContrast,
    this.unreadCount = 0,
  });

  final List<RefugeNavDestination> destinations;
  final String currentDestinationId;
  final ValueChanged<String> onSelectDestination;
  final bool isContrast;
  final int unreadCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    final backgroundColor = isContrast ? Colors.black : theme.scaffoldBackgroundColor;
    final topBorderColor = isContrast
        ? Colors.yellow
        : (theme.brightness == Brightness.dark
              ? _NavChrome.controlBorder
              : primary.withValues(alpha: 0.18));
    final bottomInset = _navigationBarInset(MediaQuery.of(context));

    return DecoratedBox(
      key: const Key('belong_bottom_nav_bar'),
      decoration: BoxDecoration(
        color: backgroundColor,
        border: Border(
          top: BorderSide(color: topBorderColor, width: isContrast ? 2.0 : 1.0),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        // A fixed 64dp bar clipped the labels once system text grew (#927).
        // The bar stays at least 64dp and grows with the labels. Each item
        // still fills its quarter of the width so the tap target stays large.
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: LayoutBuilder(
            builder: (context, constraints) {
              const minTapWidth = 48.0;
              final fits =
                  destinations.isEmpty || constraints.maxWidth / destinations.length >= minTapWidth;
              final items = [
                for (final destination in destinations)
                  _BottomNavItem(
                    destination: destination,
                    isSelected: destination.id == currentDestinationId,
                    isContrast: isContrast,
                    primaryColor: primary,
                    unreadCount: destination.showsUnreadBadge ? unreadCount : 0,
                    disableAnimations: disableAnimations,
                    onTap: () => onSelectDestination(destination.id),
                  ),
              ];
              // Belong 1.0 keeps four equal Expanded tabs. Extra destinations
              // that would shrink below 48dp scroll instead of shrinking.
              if (fits) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [for (final item in items) Expanded(child: item)],
                );
              }
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [for (final item in items) SizedBox(width: minTapWidth, child: item)],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _BottomNavItem extends StatelessWidget {
  const _BottomNavItem({
    required this.destination,
    required this.isSelected,
    required this.isContrast,
    required this.primaryColor,
    required this.unreadCount,
    required this.disableAnimations,
    required this.onTap,
  });

  final RefugeNavDestination destination;
  final bool isSelected;
  final bool isContrast;
  final Color primaryColor;
  final int unreadCount;
  final bool disableAnimations;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final animationDuration = disableAnimations ? Duration.zero : const Duration(milliseconds: 180);

    // Active & inactive color schemes adhering to WCAG AAA
    final Color activeColor = isContrast ? Colors.yellow : primaryColor;
    final Color inactiveColor = isContrast
        ? Colors.white
        : (theme.brightness == Brightness.dark
              ? _NavChrome.label
              : (theme.textTheme.bodyMedium?.color?.withValues(alpha: 0.72) ??
                    Colors.grey.shade600));

    final Color currentColor = isSelected ? activeColor : inactiveColor;

    final BoxDecoration pillDecoration = isSelected
        ? BoxDecoration(
            color: isContrast
                ? Colors.black
                : (theme.brightness == Brightness.dark
                      ? const Color(0xFF27382E)
                      : primaryColor.withValues(alpha: 0.14)),
            border: isContrast
                ? Border.all(color: Colors.yellow, width: 2)
                : (theme.brightness == Brightness.dark
                      ? Border.all(color: primaryColor, width: 1)
                      : null),
            borderRadius: BorderRadius.circular(16),
          )
        : const BoxDecoration(color: Colors.transparent);

    final Widget iconWidget = (destination.showsUnreadBadge && unreadCount > 0)
        ? Badge.count(
            key: const Key('bottom_nav_notifications_badge'),
            count: unreadCount,
            backgroundColor: isContrast ? Colors.yellow : primaryColor,
            textColor: isContrast
                ? Colors.black
                : (theme.brightness == Brightness.dark
                      ? theme.colorScheme.onPrimary
                      : Colors.white),
            child: Icon(
              destination.icon,
              key: Key('bottom_nav_icon_${destination.id}'),
              color: currentColor,
              size: 22,
            ),
          )
        : Icon(
            destination.icon,
            key: Key('bottom_nav_icon_${destination.id}'),
            color: currentColor,
            size: 22,
          );

    return Semantics(
      button: true,
      identifier: destination.semanticsIdentifier,
      selected: isSelected,
      label: '${destination.label} tab${isSelected ? ", active" : ""}',
      child: Tooltip(
        message: destination.label,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: Key('bottom_nav_tab_${destination.id}'),
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: SizedBox(
              width: double.infinity,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedContainer(
                        duration: animationDuration,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                        decoration: pillDecoration,
                        child: iconWidget,
                      ),
                      const SizedBox(height: 2),
                      // Two lines split "Notifications" into "Notificat" /
                      // "ions" once the word is wider than the tab (#932).
                      // One line ellipsizes instead. The tooltip and the
                      // semantics label above still say the whole word.
                      Text(
                        destination.label,
                        key: Key('bottom_nav_label_${destination.id}'),
                        maxLines: 1,
                        softWrap: false,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                          color: currentColor,
                          letterSpacing: 0.1,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
