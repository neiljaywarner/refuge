import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:powersync/powersync.dart';

import '../../../core/config/app_flavor.dart';
import '../../../core/config/feature_votes_backend_mode.dart';
import '../../../core/sync/feature_votes_powersync_bootstrap.dart';
import '../../../core/sync/gateway_powersync_connector.dart';
import '../domain/feature_votes_repository.dart';
import 'feature_voting_repository.dart';
import 'firestore_feature_votes_repository.dart';
import 'member_feedback_bridge.dart';
import 'powersync_feature_votes_repository.dart';
import '../../reflections/data/posts_sync_providers.dart';

/// Feature-votes backend flag. Defaults to [BackendMode.firestore].
///
/// Production is taken from the effective [appFlavorProvider], so
/// `lib/main_prod.dart` stays on Firestore even without `FLAVOR=prod`.
final backendModeProvider = Provider<BackendMode>(
  (ref) => resolveFeatureVotesBackendMode(
    define: kFeatureVotesBackendDefine,
    isProduction: ref.watch(appFlavorProvider).isProduction,
    powerSyncAvailable: refugePowerSyncBackendConfigured,
  ),
);

/// Optional local PowerSync database for Feature Votes.
///
/// Defaults to `null` so CI and tests stay on the in-memory fallback unless a
/// non-prod startup path or a test injects an opened database.
final featureVotesSyncDatabaseProvider = Provider<PowerSyncDatabase?>((ref) => null);

/// Latest terminal Feature Votes upload refusal.
///
/// Startup can pass `onUploadRejected` on [GatewayPowerSyncConnector] to write
/// this provider when `/batch` returns a terminal 4xx, and `onUploadConfirmed`
/// to clear it after a later 2xx delivery. Vote-sheet banner wiring stays out
/// of this slice so no presentation file changes.
final featureVotesUploadFailureProvider =
    NotifierProvider<FeatureVotesUploadFailureNotifier, GatewayUploadFailure?>(
      FeatureVotesUploadFailureNotifier.new,
    );

/// Follows the live connector's terminal upload outcomes from startup.
class FeatureVotesUploadFailureNotifier extends Notifier<GatewayUploadFailure?> {
  @override
  GatewayUploadFailure? build() {
    final subscription = featureVotesUploadFailureChanges.stream.listen(
      (failure) => state = failure,
    );
    ref.onDispose(subscription.cancel);
    return latestFeatureVotesUploadFailure;
  }
}

/// Active [FeatureVotesRepository]. Firestore unless PowerSync is selected.
///
/// Belong 1.0 Feature Votes reads and votes go through this provider.
/// Production stays on Firestore; PowerSync is a non-prod/QA override.
///
/// An in-memory catalog override keeps tallies on the catalog so tests and
/// callers that replace only [featureVotingRepositoryProvider] never open
/// Firestore, and hydration does not wipe those catalog tallies.
///
/// [BackendMode.powersync] uses the synced repository only when
/// [featureVotesSyncDatabaseProvider] is set. Missing `GATEWAY_BASE_URL` /
/// `POWERSYNC_URL` leaves that provider null, so CI stays offline.
final featureVotesRepositoryProvider = Provider<FeatureVotesRepository>((ref) {
  if (ref.watch(featureVotingRepositoryProvider).target == .inMemory) {
    return CatalogIsolatedFeatureVotesRepository();
  }
  return switch (ref.watch(backendModeProvider)) {
    .firestore => FirestoreFeatureVotesRepository(),
    .powersync => switch (ref.watch(featureVotesSyncDatabaseProvider)) {
      final database? => PowerSyncFeatureVotesRepository.synced(
        database: database,
        requireSyncOwner: true,
      ),
      // Without a startup failure, offline builds and tests keep the local adapter.
      null =>
        refugePowerSyncStartupFailed
            ? FirestoreFeatureVotesRepository()
            : PowerSyncFeatureVotesRepository(),
    },
  };
});

/// Signed-in member id used when persisting Feature Votes. Tests override this.
final featureVotesMemberIdProvider = Provider<String? Function()>((ref) => readCurrentMemberId);
