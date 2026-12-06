// SKELETON: One small type per Belong feature module that will sync through
// self-hosted Postgres 16 + PowerSync Open Edition (storage: type: postgresql).
// Deterministic client ids (#977) apply at the gateway layer, not here.

/// Shared shape for a module's replicated Postgres table name.
abstract interface class BelongSyncBoundary {
  /// Feature folder name under `lib/src/features/`.
  String get moduleName;

  /// Target table in Postgres (sync rules TBD).
  String get postgresTable;
}

// --- Core social (belong-qa parity) ---

/// `lib/src/features/auth`
final class AuthSyncBoundary implements BelongSyncBoundary {
  const AuthSyncBoundary();

  @override
  String get moduleName => 'auth';

  @override
  String get postgresTable => 'belong_auth_profiles';
}

/// Feed / reflections (`lib/src/features/reflections`)
final class ReflectionsSyncBoundary implements BelongSyncBoundary {
  const ReflectionsSyncBoundary();

  @override
  String get moduleName => 'reflections';

  @override
  String get postgresTable => 'belong_reflection_posts';
}

/// Fellowship spaces directory (`lib/src/features/fellowship_spaces`)
final class FellowshipSpacesSyncBoundary implements BelongSyncBoundary {
  const FellowshipSpacesSyncBoundary();

  @override
  String get moduleName => 'fellowship_spaces';

  @override
  String get postgresTable => 'belong_fellowship_spaces';
}

/// Direct messages (`lib/src/features/messages`)
final class MessagesSyncBoundary implements BelongSyncBoundary {
  const MessagesSyncBoundary();

  @override
  String get moduleName => 'messages';

  @override
  String get postgresTable => 'belong_direct_messages';
}

/// In-app feedback + voting (`lib/src/features/feedback`)
final class FeedbackSyncBoundary implements BelongSyncBoundary {
  const FeedbackSyncBoundary();

  @override
  String get moduleName => 'feedback';

  @override
  String get postgresTable => 'belong_member_feedback';
}

// --- Members, moderation, calendar ---

/// Member directory / avatars (`lib/src/features/profile`)
final class ProfileSyncBoundary implements BelongSyncBoundary {
  const ProfileSyncBoundary();

  @override
  String get moduleName => 'profile';

  @override
  String get postgresTable => 'belong_member_profiles';
}

/// Calm notification prefs (`lib/src/features/notifications`)
final class NotificationsSyncBoundary implements BelongSyncBoundary {
  const NotificationsSyncBoundary();

  @override
  String get moduleName => 'notifications';

  @override
  String get postgresTable => 'belong_notification_preferences';
}

/// Bans, soft-delete audit (`lib/src/features/admin`)
final class AdminSyncBoundary implements BelongSyncBoundary {
  const AdminSyncBoundary();

  @override
  String get moduleName => 'admin';

  @override
  String get postgresTable => 'belong_admin_moderation';
}

/// Fellowship events (`lib/src/features/events`)
final class EventsSyncBoundary implements BelongSyncBoundary {
  const EventsSyncBoundary();

  @override
  String get moduleName => 'events';

  @override
  String get postgresTable => 'belong_events';
}

// --- Supporting data planes ---

/// Uploaded media metadata (`lib/src/features/storage`)
final class StorageSyncBoundary implements BelongSyncBoundary {
  const StorageSyncBoundary();

  @override
  String get moduleName => 'storage';

  @override
  String get postgresTable => 'belong_media_assets';
}

/// Account erasure queue (`lib/src/features/account_deletion`)
final class AccountDeletionSyncBoundary implements BelongSyncBoundary {
  const AccountDeletionSyncBoundary();

  @override
  String get moduleName => 'account_deletion';

  @override
  String get postgresTable => 'belong_account_deletion_requests';
}

/// Cross-feature search index (`lib/src/features/search`)
final class SearchSyncBoundary implements BelongSyncBoundary {
  const SearchSyncBoundary();

  @override
  String get moduleName => 'search';

  @override
  String get postgresTable => 'belong_search_documents';
}

/// All boundaries planned for Belong QA Postgres sync in this milestone.
const List<BelongSyncBoundary> belongQaSyncBoundaries = [
  AuthSyncBoundary(),
  ReflectionsSyncBoundary(),
  FellowshipSpacesSyncBoundary(),
  MessagesSyncBoundary(),
  FeedbackSyncBoundary(),
  ProfileSyncBoundary(),
  NotificationsSyncBoundary(),
  AdminSyncBoundary(),
  EventsSyncBoundary(),
  StorageSyncBoundary(),
  AccountDeletionSyncBoundary(),
  SearchSyncBoundary(),
];
