import 'feature_votes_backend_mode.dart';

/// Compile-time `SAVED_POSTS_BACKEND` value. Empty / unknown → Firestore.
///
/// Distinct from [kFeatureVotesBackendDefine] so flipping Feature Votes never
/// flips Save for Later bookmarks, and vice versa.
const String kSavedPostsBackendDefine = String.fromEnvironment(
  'SAVED_POSTS_BACKEND',
  defaultValue: 'firestore',
);

/// Resolves the saved-posts backend. [isProduction] locks Firestore.
BackendMode resolveSavedPostsBackendMode({required String define, required bool isProduction}) {
  if (isProduction) return .firestore;
  return switch (define.trim().toLowerCase()) {
    'powersync' => .powersync,
    _ => .firestore,
  };
}

/// Compile-time default used when no flavor override is available.
BackendMode get configuredSavedPostsBackendMode =>
    resolveSavedPostsBackendMode(define: kSavedPostsBackendDefine, isProduction: false);
