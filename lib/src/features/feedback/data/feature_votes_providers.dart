import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/config/app_flavor.dart';
import '../../../core/config/feature_votes_backend_mode.dart';
import '../domain/feature_votes_repository.dart';
import 'firestore_feature_votes_repository.dart';
import 'member_feedback_bridge.dart';
import 'powersync_feature_votes_repository.dart';

/// Feature-votes backend flag. Defaults to [BackendMode.firestore].
///
/// Production is taken from the effective [appFlavorProvider], so
/// `lib/main_prod.dart` stays on Firestore even without `FLAVOR=prod`.
final backendModeProvider = Provider<BackendMode>(
  (ref) => resolveFeatureVotesBackendMode(
    define: kFeatureVotesBackendDefine,
    isProduction: ref.watch(appFlavorProvider).isProduction,
  ),
);

/// Active [FeatureVotesRepository]. Firestore unless PowerSync is selected.
///
/// Belong 1.0 Feature Votes reads and votes go through this provider.
/// Production stays on Firestore; PowerSync is a non-prod/QA override.
final featureVotesRepositoryProvider = Provider<FeatureVotesRepository>(
  (ref) => switch (ref.watch(backendModeProvider)) {
    .firestore => FirestoreFeatureVotesRepository(),
    .powersync => PowerSyncFeatureVotesRepository(),
  },
);

/// Signed-in member id used when persisting Feature Votes. Tests override this.
final featureVotesMemberIdProvider = Provider<String? Function()>((ref) => readCurrentMemberId);
