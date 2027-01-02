import 'package:powersync/powersync.dart';

import '../../../core/config/posts_backend_mode.dart';
import '../../../core/config/feature_votes_backend_mode.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/sync/feature_votes_sync_schema.dart';

/// Set during startup when a non-prod PowerSync origin resolved.
bool refugePowerSyncBackendConfigured = false;

/// Set when the app starts but the PowerSync database cannot be opened.
bool refugePowerSyncStartupFailed = false;

PowerSyncDatabase? _boundDatabase;
BackendMode? _boundPostsMode;
BackendMode? _boundCommentsMode;
bool _loggedPostsWarning = false;
bool _loggedCommentsWarning = false;

/// Binds the startup PowerSync database for posts and comments.
///
/// Production ignores this binding. Call it before [PostRepositoryFactory.create].
void bindPostsSyncDatabase(
  PowerSyncDatabase database, {
  BackendMode? postsMode,
  BackendMode? commentsMode,
}) {
  _boundDatabase = database;
  _boundPostsMode = postsMode;
  _boundCommentsMode = commentsMode;
}

/// Clears bindings between tests.
void resetPostsSyncSelection() {
  _boundDatabase = null;
  _boundPostsMode = null;
  _boundCommentsMode = null;
  _loggedPostsWarning = false;
  _loggedCommentsWarning = false;
  refugePowerSyncBackendConfigured = false;
  refugePowerSyncStartupFailed = false;
}

PowerSyncDatabase? get boundPostsSyncDatabase => _boundDatabase;

bool get _syncDefinesConfigured =>
    refugePowerSyncBackendConfigured || RefugeSyncEndpointConfig.fromEnvironment() != null;

BackendMode selectedPostsBackendMode({required bool isProduction}) {
  if (isProduction) return .firestore;
  return _boundPostsMode ??
      resolvePostsBackendMode(
        define: kPostsBackendDefine,
        isProduction: false,
        powerSyncAvailable: _syncDefinesConfigured,
      );
}

BackendMode selectedCommentsBackendMode({required bool isProduction}) {
  if (isProduction) return .firestore;
  return _boundCommentsMode ??
      resolveCommentsBackendMode(
        define: kCommentsBackendDefine,
        isProduction: false,
        powerSyncAvailable: _syncDefinesConfigured,
      );
}

/// True when posts or comments are on PowerSync and a database is bound.
bool get powerSyncFeedActive =>
    boundPostsSyncDatabase != null &&
    (selectedPostsBackendMode(isProduction: false) == .powersync ||
        selectedCommentsBackendMode(isProduction: false) == .powersync);

/// Database to use for posts, or null when the caller should stay on Firestore.
PowerSyncDatabase? postsDatabaseOrFirestore({required bool isProduction}) {
  if (selectedPostsBackendMode(isProduction: isProduction) != .powersync) return null;
  final database = _boundDatabase;
  if (database == null && !_loggedPostsWarning) {
    AppLogger.warning(
      '⚠️ [Posts] POSTS_BACKEND=powersync but no PowerSync database is bound. '
      'Using Firestore so posts are not kept only in memory.',
    );
    _loggedPostsWarning = true;
  }
  return database;
}

/// Database to use for comments, or null when the caller should stay on Firestore.
PowerSyncDatabase? commentsDatabaseOrFirestore({required bool isProduction}) {
  if (selectedCommentsBackendMode(isProduction: isProduction) != .powersync) return null;
  final database = _boundDatabase;
  if (database == null && !_loggedCommentsWarning) {
    AppLogger.warning(
      '⚠️ [Comments] COMMENTS_BACKEND=powersync but no PowerSync database is bound. '
      'Using Firestore so comments are not kept only in memory.',
    );
    _loggedCommentsWarning = true;
  }
  return database;
}
