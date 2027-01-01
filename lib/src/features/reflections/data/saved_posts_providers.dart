import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:powersync/powersync.dart';

import '../../../core/config/app_flavor.dart';
import '../../../core/config/feature_votes_backend_mode.dart';
import '../../../core/config/saved_posts_backend_mode.dart';
import '../../../core/logging/app_logger.dart';
import '../domain/saved_posts_repository.dart';
import 'firestore_saved_posts_repository.dart';
import 'powersync_saved_posts_repository.dart';
import 'saved_posts_fallback_journal.dart';

PowerSyncSavedPostsRepository? _sharedSyncedSavedPosts;
PowerSyncDatabase? _sharedSyncedDatabase;
BackendMode? _boundBackendMode;
PowerSyncDatabase? _boundDatabase;
bool _hasLoggedPowerSyncWarning = false;
final SavedPostsFallbackJournal _fallbackJournal = SavedPostsFallbackJournal();

/// Firestore fallback used when PowerSync was requested but no SQLite database
/// is bound. Records mutations in [_fallbackJournal] so removals and saves
/// reconcile into SQLite once a database is bound again (#1212).
class _FallbackFirestoreSavedPostsRepository extends FirestoreSavedPostsRepository {
  _FallbackFirestoreSavedPostsRepository({
    required this._journal,
    super.customFirestore,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final SavedPostsFallbackJournal _journal;
  final DateTime Function() _clock;

  Map<String, dynamic> _normalizeSaveData(String postId, Map<String, dynamic> data) {
    final savedAt = readSavedAt(data['savedAt']) ?? _clock().toUtc();
    return <String, dynamic>{
      ...data,
      'id': postId,
      'isSaved': true,
      'savedAt': savedAt.toIso8601String(),
    };
  }

  @override
  Future<void> save({
    required String uid,
    required String postId,
    required Map<String, dynamic> data,
  }) async {
    if (uid.trim().isEmpty || postId.trim().isEmpty) return;
    final normalized = _normalizeSaveData(postId, data);
    await super.save(uid: uid, postId: postId, data: normalized);
    await _journal.recordSave(uid: uid, postId: postId, data: normalized);
  }

  @override
  Future<void> remove({required String uid, required String postId}) async {
    if (uid.trim().isEmpty || postId.trim().isEmpty) return;
    await super.remove(uid: uid, postId: postId);
    await _journal.recordRemove(uid: uid, postId: postId);
  }
}

/// Builds the unbound PowerSync fallback repository with injected dependencies
/// for tests verifying Firestore + fallback journal parity.
@visibleForTesting
SavedPostsRepository createFallbackFirestoreSavedPostsRepositoryForTesting({
  required SavedPostsFallbackJournal journal,
  FirebaseFirestore? customFirestore,
  DateTime Function()? clock,
}) => _FallbackFirestoreSavedPostsRepository(
  journal: journal,
  customFirestore: customFirestore,
  clock: clock,
);

/// Selects the PowerSync [database] for Saved Posts, for Riverpod readers and
/// [SavedPostsStore] alike.
///
/// Binding a database selects PowerSync unless [backendMode] says otherwise.
/// Startup must call this before `PostRepositoryFactory.create`, because that
/// constructor reads bookmarks before any provider exists. Production ignores it.
void bindSavedPostsDatabase(PowerSyncDatabase database, {BackendMode? backendMode}) {
  _boundDatabase = database;
  _boundBackendMode = backendMode ?? .powersync;
}

/// Overrides the selected backend mode without binding a database, for tests
/// covering the unbound PowerSync fallback path (#1212).
@visibleForTesting
void setSavedPostsBackendModeForTesting(BackendMode? backendMode) {
  _boundBackendMode = backendMode;
}

/// Clears the bound backend. Tests call this so a later store does not keep a
/// previous container's PowerSync database.
void resetSavedPostsRepositorySelection() {
  _boundBackendMode = null;
  _boundDatabase = null;
  _sharedSyncedSavedPosts = null;
  _sharedSyncedDatabase = null;
  _fallbackJournal.resetInFlight();
}

SavedPostsRepository _powerSyncRepository(PowerSyncDatabase? database) {
  if (database == null) {
    if (!_hasLoggedPowerSyncWarning) {
      AppLogger.warning(
        '⚠️ [Saved Posts] SAVED_POSTS_BACKEND=powersync but no PowerSync database is bound. '
        'Using Firestore so bookmarks are not kept only in memory.',
      );
      _hasLoggedPowerSyncWarning = true;
    }
    return _FallbackFirestoreSavedPostsRepository(journal: _fallbackJournal);
  }
  if (!identical(_sharedSyncedDatabase, database) || _sharedSyncedSavedPosts == null) {
    _sharedSyncedDatabase = database;
    _sharedSyncedSavedPosts = PowerSyncSavedPostsRepository.synced(
      database: database,
      fallbackJournal: _fallbackJournal,
    );
  }
  return _sharedSyncedSavedPosts!;
}

/// Production always uses Firestore, otherwise a bound database wins over the compile-time flag.
BackendMode _selectedBackendMode({required bool isProduction}) => isProduction
    ? .firestore
    : _boundBackendMode ??
          resolveSavedPostsBackendMode(
            define: kSavedPostsBackendDefine,
            isProduction: isProduction,
          );

/// Saved-posts backend flag. Defaults to [BackendMode.firestore].
///
/// Production is taken from the effective [appFlavorProvider], so
/// `lib/main_prod.dart` stays on Firestore even without `FLAVOR=prod`.
final savedPostsBackendModeProvider = Provider<BackendMode>(
  (ref) => _selectedBackendMode(isProduction: ref.watch(appFlavorProvider).isProduction),
);

/// Active [SavedPostsRepository]. Firestore unless PowerSync is selected.
final savedPostsRepositoryProvider = Provider<SavedPostsRepository>(
  (ref) => switch (ref.watch(savedPostsBackendModeProvider)) {
    .firestore => FirestoreSavedPostsRepository(),
    .powersync => _powerSyncRepository(_boundDatabase),
  },
);

/// Resolves the saved-posts adapter for callers outside Riverpod.
///
/// [environment] `prod` locks Firestore. [override] wins when provided.
/// Uses the database from [bindSavedPostsDatabase], so [SavedPostsStore] feed
/// bookmarks hit the same SQLite table as [savedPostsRepositoryProvider].
SavedPostsRepository resolveSavedPostsRepository({
  required String environment,
  SavedPostsRepository? override,
}) {
  if (override != null) return override;
  return switch (_selectedBackendMode(isProduction: environment == 'prod')) {
    .firestore => FirestoreSavedPostsRepository(),
    .powersync => _powerSyncRepository(_boundDatabase),
  };
}
