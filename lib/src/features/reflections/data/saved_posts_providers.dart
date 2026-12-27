import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:powersync/powersync.dart';

import '../../../core/config/app_flavor.dart';
import '../../../core/config/feature_votes_backend_mode.dart';
import '../../../core/config/saved_posts_backend_mode.dart';
import '../domain/saved_posts_repository.dart';
import 'firestore_saved_posts_repository.dart';
import 'powersync_saved_posts_repository.dart';

PowerSyncSavedPostsRepository? _sharedPowerSyncSavedPosts;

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
final savedPostsRepositoryProvider = Provider<SavedPostsRepository>(
  (ref) => switch (ref.watch(savedPostsBackendModeProvider)) {
    .firestore => FirestoreSavedPostsRepository(),
    .powersync => switch (ref.watch(savedPostsSyncDatabaseProvider)) {
      final database? => PowerSyncSavedPostsRepository.synced(database: database),
      null => _sharedPowerSyncSavedPosts ??= PowerSyncSavedPostsRepository(),
    },
  },
);

/// Resolves the saved-posts adapter for callers outside Riverpod.
///
/// [environment] `prod` locks Firestore. [override] wins when provided.
SavedPostsRepository resolveSavedPostsRepository({
  required String environment,
  SavedPostsRepository? override,
}) =>
    override ??
    switch (resolveSavedPostsBackendMode(
      define: kSavedPostsBackendDefine,
      isProduction: environment == 'prod',
    )) {
      .firestore => FirestoreSavedPostsRepository(),
      .powersync => _sharedPowerSyncSavedPosts ??= PowerSyncSavedPostsRepository(),
    };
