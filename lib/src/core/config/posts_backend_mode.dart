import 'feature_votes_backend_mode.dart';

/// Compile-time `POSTS_BACKEND` value. Empty means auto: PowerSync when the
/// pre-prod sync stack is configured, otherwise Firestore.
const String kPostsBackendDefine = String.fromEnvironment('POSTS_BACKEND');

/// Compile-time `COMMENTS_BACKEND` value. Empty means auto, same as posts.
const String kCommentsBackendDefine = String.fromEnvironment('COMMENTS_BACKEND');

/// Resolves the posts backend. [isProduction] locks Firestore.
///
/// An empty [define] selects PowerSync only when [powerSyncAvailable] is true,
/// so Firebase builds without a sync origin stay on Firestore.
BackendMode resolvePostsBackendMode({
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

/// Resolves the comments backend. [isProduction] locks Firestore.
BackendMode resolveCommentsBackendMode({
  required String define,
  required bool isProduction,
  bool powerSyncAvailable = false,
}) => resolvePostsBackendMode(
  define: define,
  isProduction: isProduction,
  powerSyncAvailable: powerSyncAvailable,
);
