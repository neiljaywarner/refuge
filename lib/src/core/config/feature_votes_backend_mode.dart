/// Option B slice 1 flag for `feature_votes` storage.
///
/// Distinct from the reflections backend enum in `post_repository_factory.dart`
/// (`local` / `sqlite` / `appwrite`). This enum is the feature-votes switch.
///
/// Production stays on [BackendMode.firestore] so live Belong v1 keeps writing
/// the current Cloud Firestore collection. An empty define selects PowerSync
/// only when the pre-prod sync stack is configured.
enum BackendMode { firestore, powersync }

/// Compile-time `FEATURE_VOTES_BACKEND` value. Empty means auto: PowerSync when
/// the pre-prod sync stack is configured, otherwise Firestore.
const String kFeatureVotesBackendDefine = String.fromEnvironment('FEATURE_VOTES_BACKEND');

/// Resolves the feature-votes backend. [isProduction] locks Firestore.
BackendMode resolveFeatureVotesBackendMode({
  required String define,
  required bool isProduction,
  bool powerSyncAvailable = false,
}) {
  if (isProduction) return .firestore;
  return switch (define.trim().toLowerCase()) {
    'powersync' => .powersync,
    'firestore' => .firestore,
    _ => powerSyncAvailable ? .powersync : .firestore,
  };
}

/// Resolves the compile-time feature-votes backend for the given flavor.
BackendMode configuredFeatureVotesBackendMode({required bool isProduction}) =>
    resolveFeatureVotesBackendMode(define: kFeatureVotesBackendDefine, isProduction: isProduction);
