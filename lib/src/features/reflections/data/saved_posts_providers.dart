import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:powersync/powersync.dart';

import '../../../core/config/app_flavor.dart';
import '../../../core/config/feature_votes_backend_mode.dart';
import '../../../core/config/saved_posts_backend_mode.dart';
import '../../../core/sync/feature_votes_sync_schema.dart';
import '../../../core/logging/app_logger.dart';
import '../domain/saved_posts_repository.dart';
import 'firestore_saved_posts_repository.dart';
import 'posts_sync_providers.dart';
import 'powersync_saved_posts_repository.dart';

PowerSyncSavedPostsRepository? _sharedSyncedSavedPosts;
PowerSyncDatabase? _sharedSyncedDatabase;
BackendMode? _boundBackendMode;
PowerSyncDatabase? _boundDatabase;
bool _hasLoggedPowerSyncWarning = false;

/// Selects the PowerSync [database] for Saved Posts, for Riverpod readers and
/// [SavedPostsStore] alike.
///
/// Binding a database selects PowerSync unless [backendMode] says otherwise.
/// Startup must call this before `PostRepositoryFactory.create`, because that
/// constructor reads bookmarks before any provider exists. Production ignores it.
void bindSavedPostsDatabase(PowerSyncDatabase database, {BackendMode? backendMode}) {
  _boundDatabase = database;
  _boundBackendMode = backendMode ?? .powersync;
}

/// Clears the bound backend. Tests call this so a later store does not keep a
/// previous container's PowerSync database.
void resetSavedPostsRepositorySelection() {
  _boundBackendMode = null;
  _boundDatabase = null;
  _sharedSyncedSavedPosts = null;
  _sharedSyncedDatabase = null;
}

SavedPostsRepository _powerSyncRepository(PowerSyncDatabase? database) {
  if (database == null) {
    if (!_hasLoggedPowerSyncWarning) {
      AppLogger.warning(
        '⚠️ [Saved Posts] SAVED_POSTS_BACKEND=powersync but no PowerSync database is bound. '
        'Using Firestore so bookmarks are not kept only in memory.',
      );
      _hasLoggedPowerSyncWarning = true;
    }
    return FirestoreSavedPostsRepository();
  }
  if (!identical(_sharedSyncedDatabase, database) || _sharedSyncedSavedPosts == null) {
    _sharedSyncedDatabase = database;
    _sharedSyncedSavedPosts = PowerSyncSavedPostsRepository.synced(database: database);
  }
  return _sharedSyncedSavedPosts!;
}

/// Production always uses Firestore, otherwise a bound database wins over the compile-time flag.
BackendMode _selectedBackendMode({required bool isProduction}) => isProduction
    ? .firestore
    : _boundBackendMode ??
          resolveSavedPostsBackendMode(
            define: kSavedPostsBackendDefine,
            isProduction: isProduction,
            powerSyncAvailable:
                refugePowerSyncBackendConfigured ||
                RefugeSyncEndpointConfig.fromEnvironment() != null,
          );

/// Saved-posts backend flag. Defaults to [BackendMode.firestore].
///
/// Production is taken from the effective [appFlavorProvider], so
/// `lib/main_prod.dart` stays on Firestore even without `FLAVOR=prod`.
final savedPostsBackendModeProvider = Provider<BackendMode>(
  (ref) => _selectedBackendMode(isProduction: ref.watch(appFlavorProvider).isProduction),
);

/// Active [SavedPostsRepository]. Firestore unless PowerSync is selected.
final savedPostsRepositoryProvider = Provider<SavedPostsRepository>(
  (ref) => switch (ref.watch(savedPostsBackendModeProvider)) {
    .firestore => FirestoreSavedPostsRepository(),
    .powersync => _powerSyncRepository(_boundDatabase),
  },
);

/// Resolves the saved-posts adapter for callers outside Riverpod.
///
/// [environment] `prod` locks Firestore. [override] wins when provided.
/// Uses the database from [bindSavedPostsDatabase], so [SavedPostsStore] feed
/// bookmarks hit the same SQLite table as [savedPostsRepositoryProvider].
SavedPostsRepository resolveSavedPostsRepository({
  required String environment,
  SavedPostsRepository? override,
}) {
  if (override != null) return override;
  return switch (_selectedBackendMode(isProduction: environment == 'prod')) {
    .firestore => FirestoreSavedPostsRepository(),
    .powersync => _powerSyncRepository(_boundDatabase),
  };
}
