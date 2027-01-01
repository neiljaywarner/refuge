import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/config/app_flavor.dart';
import '../../branding/presentation/brand_config_provider.dart';
import '../../messages/data/direct_message_mailbox.dart';
import '../../profile/domain/member_profile.dart';
import '../data/app_launcher_badge_service.dart';
import '../data/member_notification_store.dart';
import '../domain/refuge_notification.dart';
import '../domain/notification_navigation_target.dart';

export '../domain/notification_navigation_target.dart';

/// Active filter chip for Calm Notifications
enum RefugeNotificationFilter {
  inbox,
  mentions,
  directMessages,
  threads,
  following;

  String get label => switch (this) {
    RefugeNotificationFilter.inbox => 'Inbox',
    RefugeNotificationFilter.mentions => 'Mentions',
    RefugeNotificationFilter.directMessages => 'Direct Messages',
    RefugeNotificationFilter.threads => 'Threads',
    RefugeNotificationFilter.following => 'Following',
  };
}

/// Simulated in-memory notification seed for development & testing (#328, #329, #442).
final List<RefugeNotification> kInitialNotifications = [
  RefugeNotification(
    id: 'notif-mention-1',
    type: RefugeNotificationType.mention,
    authorName: 'Sarah L.',
    postTitle: 'Markan Chiasms',
    timestamp: DateTime(2026, 10, 22, 11, 55),
    isRead: false,
    spaceKey: 'theology',
    postId: 'post-markan-chiasms',
  ),
  RefugeNotification(
    id: 'notif-dm-1',
    type: RefugeNotificationType.directMessage,
    authorName: 'Marty',
    postTitle: 'Direct Message',
    commentSnippet: 'Welcome to Belong! Let me know if you need any sensory adjustments.',
    timestamp: DateTime(2026, 10, 22, 11, 30),
    isRead: false,
    conversationId: 'thread-marty',
  ),
  RefugeNotification(
    id: 'notif-reply-1',
    type: RefugeNotificationType.reply,
    authorName: 'Elena R.',
    postTitle: 'Prayer & Healing',
    timestamp: DateTime(2026, 10, 22, 11, 0),
    isRead: false,
    spaceKey: 'prayer',
    postId: 'post-prayer-healing',
  ),
  RefugeNotification(
    id: 'notif-like-1',
    type: RefugeNotificationType.like,
    authorName: 'David M.',
    postTitle: 'Sensory Friendly Worship',
    timestamp: DateTime(2026, 10, 22, 9, 0),
    isRead: false,
    spaceKey: 'fellowship',
    postId: 'post-sensory-worship',
  ),
  RefugeNotification(
    id: 'notif-following-1',
    type: RefugeNotificationType.following,
    authorName: 'Pastor Thomas',
    postTitle: 'Psalm 23 Meditations',
    timestamp: DateTime(2026, 10, 20, 12, 0),
    isRead: true,
    spaceKey: 'meditations',
    postId: 'post-psalm-23',
  ),
];

const Set<String> _belongSeedNotificationIds = {
  'notif-mention-1',
  'notif-dm-1',
  'notif-reply-1',
  'notif-like-1',
  'notif-following-1',
};

/// True for the Belong demo bell items (welcome DM, Markan chiasms, and the
/// other seeded titles). Identified by the known demo notification ids, not
/// by title or snippet text — a real notice can say "belong" (#1035 CodeRabbit).
bool isBelongSeedNotification(RefugeNotification notification) =>
    _belongSeedNotificationIds.contains(notification.id);

/// Drops Belong demo notices when [bema] is true. Other brands keep [notifications].
List<RefugeNotification> notificationsForBrand({
  required List<RefugeNotification> notifications,
  required bool bema,
}) {
  if (!bema) return notifications;
  return [
    for (final notification in notifications)
      if (!isBelongSeedNotification(notification)) notification,
  ];
}

/// StateNotifier / Notifier managing the in-app calm notification collection.
class RefugeNotificationsNotifier extends Notifier<List<RefugeNotification>> {
  RefugeNotificationsNotifier({this.badgeService, this.initialList}) {
    if (badgeService != null) {
      _explicitBadgeService = badgeService;
    }
    if (initialList != null) {
      _explicitInitialList = initialList;
    }
  }

  final AppLauncherBadgeService? badgeService;
  final List<RefugeNotification>? initialList;

  AppLauncherBadgeService? _explicitBadgeService;
  List<RefugeNotification>? _explicitInitialList;
  List<RefugeNotification>? _unitTestState;
  List<RefugeNotification>? _seeds;
  StreamSubscription<List<RefugeNotification>>? _remoteSub;

  @override
  List<RefugeNotification> get state {
    try {
      return super.state;
    } catch (_) {
      return _unitTestState ?? build();
    }
  }

  @override
  set state(List<RefugeNotification> value) {
    _unitTestState = value;
    try {
      super.state = value;
    } catch (_) {}
    _syncBadge(value);
  }

  void _syncBadge(List<RefugeNotification> list) {
    final unread = list.where((n) => !n.isRead).length;
    AppLauncherBadgeService? badge = _explicitBadgeService;
    if (badge == null) {
      try {
        badge = ref.read(appLauncherBadgeServiceProvider);
      } catch (_) {}
    }
    badge?.setBadgeCount(unread);
  }

  /// Sample notices are for dev and tests only. A real member in production
  /// starts with an empty bell and no badge (#685).
  bool get _isProduction {
    try {
      return ref.read(appFlavorProvider).isProduction;
    } catch (_) {
      return false;
    }
  }

  bool get _isBemaBrand {
    try {
      return ref.read(communityBrandConfigProvider).isBema;
    } catch (_) {
      return false;
    }
  }

  List<RefugeNotification> _seededItems() {
    final now = DateTime.now();
    final explicit = _explicitInitialList ?? initialList;
    if (explicit != null) return explicit;
    if (_isProduction || _isBemaBrand) return const [];
    return [
      kInitialNotifications[0].copyWith(
        id: 'notif-mention-1',
        timestamp: now.subtract(const Duration(minutes: 5)),
      ),
      kInitialNotifications[1].copyWith(
        id: 'notif-dm-1',
        timestamp: now.subtract(const Duration(minutes: 30)),
      ),
      kInitialNotifications[2].copyWith(
        id: 'notif-reply-1',
        timestamp: now.subtract(const Duration(hours: 1)),
      ),
      kInitialNotifications[3].copyWith(
        id: 'notif-like-1',
        timestamp: now.subtract(const Duration(hours: 3)),
      ),
      kInitialNotifications[4].copyWith(
        id: 'notif-following-1',
        timestamp: now.subtract(const Duration(days: 2)),
      ),
    ];
  }

  /// Prepends Firestore bell items for the signed-in account.
  ///
  /// Unit tests construct this notifier outside a provider, and widget tests
  /// often inject [initialList]. Both keep the seeded list and skip Firestore.
  void _bindRemoteNotifications() {
    _remoteSub?.cancel();
    _remoteSub = null;
    if (_explicitInitialList != null || initialList != null) return;
    try {
      final profile = ref.watch(memberProfileProvider);
      if (!profile.isSignedIn || profile.userId.isEmpty || profile.userId == 'guest') {
        return;
      }
      if (Firebase.apps.isEmpty) return;
      _remoteSub = ref
          .read(memberNotificationStoreProvider)
          .watchForRecipient(profile.userId)
          .listen((remote) {
            final seeds = _seeds ?? _seededItems();
            final cachedMessages = state.where(
              (n) => n.id.startsWith('dm-') && !n.id.startsWith('notif-'),
            );
            state = [...remote, ...cachedMessages, ...seeds];
          }, onError: (_, _) {});
      ref.onDispose(() {
        _remoteSub?.cancel();
      });
    } catch (_) {}
  }

  @override
  List<RefugeNotification> build() {
    final items = _seededItems();
    _seeds = items;
    _unitTestState = items;
    _syncBadge(items);
    _bindRemoteNotifications();
    return items;
  }

  void markAsRead(String notificationId) {
    state = [
      for (final n in state)
        if (n.id == notificationId) n.copyWith(isRead: true) else n,
    ];
  }

  void markAllAsRead() {
    state = [
      for (final n in state)
        if (!n.isRead) n.copyWith(isRead: true) else n,
    ];
  }

  void addNotification(RefugeNotification notification) {
    state = [notification, ...state];
  }

  void addMentionNotification({
    required String authorName,
    required String postTitle,
    required String postId,
    required String spaceKey,
    String? commentSnippet,
  }) {
    addNotification(
      RefugeNotification(
        id: 'mention-${DateTime.now().millisecondsSinceEpoch}',
        type: RefugeNotificationType.mention,
        authorName: authorName,
        postTitle: postTitle,
        postId: postId,
        spaceKey: spaceKey,
        commentSnippet: commentSnippet,
        timestamp: DateTime.now(),
        isRead: false,
      ),
    );
  }

  Future<void> syncDirectMessageNotifications(
    DirectMessageMailbox mailbox,
    String currentUserId,
  ) async {
    // Show messages already cached on this device before waiting on Firestore.
    state = mailbox.notificationsForUser(currentUserId: currentUserId, existing: state);
    if (mailbox is FirestoreDirectMessageMailbox) {
      await mailbox.hydrateFromFirestore(currentUserId);
      state = mailbox.notificationsForUser(currentUserId: currentUserId, existing: state);
    }
  }

  void addDirectMessageNotification({
    required String senderName,
    required String conversationId,
    required String snippet,
  }) {
    addNotification(
      RefugeNotification(
        id: 'dm-${DateTime.now().millisecondsSinceEpoch}',
        type: RefugeNotificationType.directMessage,
        authorName: senderName,
        postTitle: 'Direct Message',
        commentSnippet: snippet,
        conversationId: conversationId,
        timestamp: DateTime.now(),
        isRead: false,
      ),
    );
  }

  void removeNotification(String notificationId) {
    state = state.where((n) => n.id != notificationId).toList();
  }

  void clearAll() {
    state = [];
  }
}

/// Main provider for calm notifications.
final refugeNotificationsProvider =
    NotifierProvider<RefugeNotificationsNotifier, List<RefugeNotification>>(
      RefugeNotificationsNotifier.new,
    );

/// Active filter chip state provider.
final notificationActiveFilterProvider = StateProvider<RefugeNotificationFilter>(
  (ref) => RefugeNotificationFilter.inbox,
);

/// Computed provider returning total count of unread notifications.
final unreadNotificationCountProvider = Provider<int>((ref) {
  final list = notificationsForBrand(
    notifications: ref.watch(refugeNotificationsProvider),
    bema: ref.watch(communityBrandConfigProvider).isBema,
  );
  return list.where((n) => !n.isRead).length;
});

/// Alias provider for backwards compatibility (#356, #328).
final unreadNotificationsCountProvider = unreadNotificationCountProvider;

/// Computed provider filtering the notification feed according to active filter chip.
final filteredNotificationsProvider = Provider<List<RefugeNotification>>((ref) {
  final list = notificationsForBrand(
    notifications: ref.watch(refugeNotificationsProvider),
    bema: ref.watch(communityBrandConfigProvider).isBema,
  );
  final filter = ref.watch(notificationActiveFilterProvider);

  return switch (filter) {
    RefugeNotificationFilter.inbox => list,
    RefugeNotificationFilter.mentions =>
      list.where((n) => n.type == RefugeNotificationType.mention).toList(),
    RefugeNotificationFilter.directMessages =>
      list.where((n) => n.type == RefugeNotificationType.directMessage).toList(),
    RefugeNotificationFilter.threads =>
      list.where((n) => n.type == RefugeNotificationType.reply).toList(),
    RefugeNotificationFilter.following =>
      list
          .where(
            (n) =>
                n.type == RefugeNotificationType.following || n.type == RefugeNotificationType.like,
          )
          .toList(),
  };
});

/// Active navigation target requested by tapping a notification or deep link (#330).
final notificationNavigationTargetProvider = StateProvider<NotificationNavigationTarget?>(
  (ref) => null,
);
