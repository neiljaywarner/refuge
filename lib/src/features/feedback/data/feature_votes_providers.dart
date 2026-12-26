import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/config/app_flavor.dart';
import '../../../core/config/feature_votes_backend_mode.dart';
import '../domain/feature_votes_repository.dart';
import 'firestore_feature_votes_repository.dart';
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
/// Belong 1.0 screens keep using `featureVotingRepositoryProvider`. This
/// provider is the QA swap point after checksums match.
final featureVotesRepositoryProvider = Provider<FeatureVotesRepository>(
  (ref) => switch (ref.watch(backendModeProvider)) {
    .firestore => FirestoreFeatureVotesRepository(),
    .powersync => PowerSyncFeatureVotesRepository(),
  },
);
