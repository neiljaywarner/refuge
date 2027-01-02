import '../../../core/config/app_flavor.dart';
import 'reflections_post_repository.dart';
import 'local_post_repository.dart';
import 'post_repository.dart';
import 'posts_sync_providers.dart';
import 'powersync_post_repository.dart';

/// Backend selected with `--dart-define=BACKEND=...`.
///
/// The default is [BackendMode.appwrite], a legacy name for the Firestore
/// reflections repository ([ReflectionsPostRepository]). That class reads and
/// writes Cloud Firestore (`reflections` in production, `reflections_dev` on
/// the dev site) and keeps the on-device list. Sign-in stays on Firebase Auth.
///
enum BackendMode { local, sqlite, appwrite }

BackendMode get configuredBackendMode {
  const backend = String.fromEnvironment('BACKEND', defaultValue: 'appwrite');
  return switch (backend.toLowerCase()) {
    'local' => BackendMode.local,
    'sqlite' || 'postgres' || 'docker' => BackendMode.sqlite,
    _ => BackendMode.appwrite,
  };
}

class PostRepositoryFactory {
  static PostRepository create({AppFlavor flavor = AppFlavor.dev}) {
    final isDevMode = !flavor.isProduction;
    final PostRepository fallback = switch (configuredBackendMode) {
      BackendMode.appwrite => ReflectionsPostRepository(isDevMode: isDevMode),
      BackendMode.sqlite || BackendMode.local => LocalPostRepository(isDevMode: isDevMode),
    };
    final database = postsDatabaseOrFirestore(isProduction: flavor.isProduction);
    if (database == null) return fallback;
    // PowerSync is the feed store. A local fallback keeps bookmarks and the
    // in-memory list without opening Firestore on the pre-prod stack.
    return PowerSyncPostRepository(
      database: database,
      fallback: LocalPostRepository(isDevMode: isDevMode),
    );
  }
}
