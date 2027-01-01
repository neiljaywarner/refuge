import 'feature_votes_backend_mode.dart';

/// Compile-time `SAVED_POSTS_BACKEND` value. Empty means auto: PowerSync when
/// the pre-prod sync stack is configured, otherwise Firestore.
///
/// Distinct from [kFeatureVotesBackendDefine] so flipping Feature Votes never
/// flips Save for Later bookmarks, and vice versa.
const String kSavedPostsBackendDefine = String.fromEnvironment('SAVED_POSTS_BACKEND');

/// Resolves the saved-posts backend. [isProduction] locks Firestore.
BackendMode resolveSavedPostsBackendMode({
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

/// Resolves the compile-time saved-posts backend for the given flavor.
BackendMode configuredSavedPostsBackendMode({required bool isProduction}) =>
    resolveSavedPostsBackendMode(define: kSavedPostsBackendDefine, isProduction: isProduction);
