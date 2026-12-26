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

/// Compile-time flavor. Production never leaves Firestore in this slice.
const String _kFlavorDefine = String.fromEnvironment('FLAVOR', defaultValue: 'dev');

/// Resolves the feature-votes backend. [isProduction] locks Firestore.
BackendMode resolveFeatureVotesBackendMode({required String define, required bool isProduction}) {
  if (isProduction) return .firestore;
  return switch (define.trim().toLowerCase()) {
    'powersync' => .powersync,
    _ => .firestore,
  };
}

/// Active feature-votes backend for this build.
BackendMode get configuredFeatureVotesBackendMode => resolveFeatureVotesBackendMode(
  define: kFeatureVotesBackendDefine,
  isProduction: _kFlavorDefine.trim().toLowerCase() == 'prod',
);
