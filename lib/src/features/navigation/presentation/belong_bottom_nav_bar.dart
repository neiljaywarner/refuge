import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_navigation_ui/refuge_navigation_ui.dart' hide BelongBottomNavBar;
import 'package:refuge_navigation_ui/refuge_navigation_ui.dart' as navigation_ui;

import '../../notifications/presentation/notifications_controller.dart';
import '../../profile/domain/member_profile.dart';

export 'package:refuge_navigation_ui/refuge_navigation_ui.dart'
    show BelongBottomTab, RefugeNavDestination, belongBottomNavDestinations;

final activeBottomTabProvider = StateProvider<BelongBottomTab>((ref) => BelongBottomTab.home);

/// Belong 1.0 bottom bar. Unread counts stay in the app; layout lives in the package.
class BelongBottomNavBar extends HookConsumerWidget {
  const BelongBottomNavBar({
    super.key,
    required this.currentTab,
    required this.onSelectTab,
    required this.isContrast,
  });

  final BelongBottomTab currentTab;
  final ValueChanged<BelongBottomTab> onSelectTab;
  final bool isContrast;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentUserProfileProvider);
    final unreadNotificationsCount = profile.isSignedIn
        ? ref.watch(unreadNotificationsCountProvider)
        : 0;

    return navigation_ui.BelongBottomNavBar(
      currentTab: currentTab,
      onSelectTab: onSelectTab,
      isContrast: isContrast,
      unreadNotificationsCount: unreadNotificationsCount,
    );
  }
}
