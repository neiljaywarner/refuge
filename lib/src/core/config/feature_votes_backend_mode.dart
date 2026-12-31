/// Option B slice 1 flag for `feature_votes` storage.
///
/// Distinct from the reflections backend enum in `post_repository_factory.dart`
/// (`local` / `sqlite` / `appwrite`). This enum is the feature-votes switch.
///
/// Production and unset builds stay on [BackendMode.firestore] so live Belong
/// v1 keeps writing the current Cloud Firestore collection.
enum BackendMode { firestore, powersync }

/// Compile-time `FEATURE_VOTES_BACKEND` value. Empty / unknown → Firestore.
const String kFeatureVotesBackendDefine = String.fromEnvironment(
  'FEATURE_VOTES_BACKEND',
  defaultValue: 'firestore',
);

/// Resolves the feature-votes backend. [isProduction] locks Firestore.
BackendMode resolveFeatureVotesBackendMode({required String define, required bool isProduction}) {
  if (isProduction) return .firestore;
  return switch (define.trim().toLowerCase()) {
    'powersync' => .powersync,
    _ => .firestore,
  };
}

/// Resolves the compile-time feature-votes backend for the given flavor.
BackendMode configuredFeatureVotesBackendMode({required bool isProduction}) =>
    resolveFeatureVotesBackendMode(define: kFeatureVotesBackendDefine, isProduction: isProduction);
