import 'feature_votes_backend_mode.dart';

/// Compile-time `POSTS_BACKEND` value. Empty / unknown → Firestore.
const String kPostsBackendDefine = String.fromEnvironment(
  'POSTS_BACKEND',
  defaultValue: 'firestore',
);

/// Compile-time `COMMENTS_BACKEND` value. Empty / unknown → Firestore.
const String kCommentsBackendDefine = String.fromEnvironment(
  'COMMENTS_BACKEND',
  defaultValue: 'firestore',
);

/// Resolves the posts backend. [isProduction] locks Firestore.
BackendMode resolvePostsBackendMode({required String define, required bool isProduction}) {
  if (isProduction) return .firestore;
  return switch (define.trim().toLowerCase()) {
    'powersync' => .powersync,
    _ => .firestore,
  };
}

/// Resolves the comments backend. [isProduction] locks Firestore.
BackendMode resolveCommentsBackendMode({required String define, required bool isProduction}) =>
    resolvePostsBackendMode(define: define, isProduction: isProduction);
