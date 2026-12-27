import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:powersync/powersync.dart';

import '../../../core/config/app_flavor.dart';
import '../../../core/config/feature_votes_backend_mode.dart';
import '../../../core/config/saved_posts_backend_mode.dart';
import '../domain/saved_posts_repository.dart';
import 'firestore_saved_posts_repository.dart';
import 'powersync_saved_posts_repository.dart';

PowerSyncSavedPostsRepository? _sharedPowerSyncSavedPosts;
PowerSyncSavedPostsRepository? _sharedSyncedSavedPosts;
PowerSyncDatabase? _sharedSyncedDatabase;
BackendMode? _boundBackendMode;
PowerSyncDatabase? _boundDatabase;

/// Records the Riverpod-selected backend so [SavedPostsStore] resolves the
/// same repository as [savedPostsRepositoryProvider].
void bindSavedPostsRepositorySelection({
  required BackendMode backendMode,
  PowerSyncDatabase? database,
}) {
  _boundBackendMode = backendMode;
  _boundDatabase = database;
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
    return _sharedPowerSyncSavedPosts ??= PowerSyncSavedPostsRepository();
  }
  if (!identical(_sharedSyncedDatabase, database) || _sharedSyncedSavedPosts == null) {
    _sharedSyncedDatabase = database;
    _sharedSyncedSavedPosts = PowerSyncSavedPostsRepository.synced(database: database);
  }
  return _sharedSyncedSavedPosts!;
}

/// Optional local PowerSync database for Saved Posts.
///
/// Defaults to `null` so CI and tests stay on the in-memory fallback unless a
/// non-prod startup path or a test injects an opened database.
final savedPostsSyncDatabaseProvider = Provider<PowerSyncDatabase?>((ref) => null);

/// Saved-posts backend flag. Defaults to [BackendMode.firestore].
///
/// Production is taken from the effective [appFlavorProvider], so
/// `lib/main_prod.dart` stays on Firestore even without `FLAVOR=prod`.
final savedPostsBackendModeProvider = Provider<BackendMode>(
  (ref) => resolveSavedPostsBackendMode(
    define: kSavedPostsBackendDefine,
    isProduction: ref.watch(appFlavorProvider).isProduction,
  ),
);

/// Active [SavedPostsRepository]. Firestore unless PowerSync is selected.
final savedPostsRepositoryProvider = Provider<SavedPostsRepository>((ref) {
  final mode = ref.watch(savedPostsBackendModeProvider);
  final database = ref.watch(savedPostsSyncDatabaseProvider);
  bindSavedPostsRepositorySelection(backendMode: mode, database: database);
  return switch (mode) {
    .firestore => FirestoreSavedPostsRepository(),
    .powersync => _powerSyncRepository(database),
  };
});

/// Resolves the saved-posts adapter for callers outside Riverpod.
///
/// [environment] `prod` locks Firestore. [override] wins when provided.
/// After [savedPostsRepositoryProvider] is read, this uses the same bound
/// backend and database so [SavedPostsStore] feed bookmarks hit SQLite.
SavedPostsRepository resolveSavedPostsRepository({
  required String environment,
  SavedPostsRepository? override,
}) {
  if (override != null) return override;
  if (environment == 'prod') return FirestoreSavedPostsRepository();
  final mode =
      _boundBackendMode ??
      resolveSavedPostsBackendMode(define: kSavedPostsBackendDefine, isProduction: false);
  return switch (mode) {
    .firestore => FirestoreSavedPostsRepository(),
    .powersync => _powerSyncRepository(_boundDatabase),
  };
}
