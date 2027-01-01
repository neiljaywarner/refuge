import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:powersync/powersync.dart';
import 'package:sqlite_async/sqlite_async.dart' show SqliteDatabase, SqliteWriteContext;

import '../config/app_flavor.dart';
import '../config/feature_votes_backend_mode.dart';
import '../logging/app_logger.dart';
import '../../features/auth/data/preprod_demo_token_client.dart';
import '../../features/auth/domain/preprod_demo_account.dart';
import 'feature_votes_sync_schema.dart';
import 'gateway_powersync_connector.dart';
import 'saved_posts_sync_schema.dart';
import 'secure_origin.dart';

/// Factory for opening a [PowerSyncDatabase]. Overridden in unit tests.
typedef PowerSyncDatabaseOpener = PowerSyncDatabase Function({
  required Schema schema,
  required String path,
});

/// Live non-prod PowerSync runtime handle created during app startup.
///
/// Each signed-in member gets their own connector. A connector caches its sync
/// JWT, so reusing one would upload the next member's votes as the previous member.
class FeatureVotesPowerSyncHandle {
  FeatureVotesPowerSyncHandle._({
    required this.database,
    required this.endpoints,
    required this._getIdToken,
    this._httpClient,
    this._demoToken,
  });

  /// Opened local PowerSync SQLite database.
  final PowerSyncDatabase database;

  /// Resolved gateway and sync origins.
  final RefugeSyncEndpointConfig endpoints;

  final Future<String?> Function(String uid) _getIdToken;
  final http.Client? _httpClient;
  StreamSubscription<String?>? _authSubscription;
  Future<void> _pending = Future.value();
  GatewayPowerSyncConnector? _connector;
  final String? Function()? _demoToken;

  String? _lastAuthUid;
  VoidCallback? _demoListener;

  void _listen(Stream<String?> authUids) => _authSubscription = authUids.listen((uid) {
    _lastAuthUid = uid;
    if (preProdDemoSessionStore.isActive) return;
    _pending = _pending.then((_) => _switchTo(uid));
  });

  /// Runs one auth change at a time so a slow disconnect cannot undo a later sign-in.
  Future<void> _switchTo(String? uid) async {
    try {
      await database.disconnect();
      _connector?.close();
      _connector = null;
      if (uid == null) return;
      await _claimQueue(uid);
      final connector = _connector = GatewayPowerSyncConnector(
        gatewayBaseUrl: endpoints.gatewayBaseUrl,
        powerSyncUrl: endpoints.powerSyncUrl,
        getIdToken: () => _getIdToken(uid),
        demoToken: uid == kPreProdDemoUserId ? _demoToken : null,
        renewDemoToken: uid == kPreProdDemoUserId ? _renewDemoSession : null,
        onDemoSessionExpired: uid == kPreProdDemoUserId ? preProdDemoSessionStore.clear : null,
        httpClient: _httpClient,
      );
      await database.connect(connector: connector);
    } catch (error, stack) {
      AppLogger.warning('⚠️ [PowerSync] Auth change not applied: $error', error, stack);
    }
  }

  /// Renews the in-memory demo session from `POST /api/auth/demo-token`.
  ///
  /// Returns the new token, or `null` when the gateway refuses or is unreachable.
  /// Does not notify listeners, so a renewal does not reconnect PowerSync.
  Future<String?> _renewDemoSession() async {
    if (!preProdDemoSessionStore.isActive) return null;
    final generation = preProdDemoSessionStore.generation;
    final client = PreProdDemoTokenClient(
      gatewayBaseUrl: endpoints.gatewayBaseUrl,
      httpClient: _httpClient,
    );
    try {
      final session = await client.fetchSession();
      // The demo session ended or restarted while the request was in flight.
      if (!preProdDemoSessionStore.isActive || preProdDemoSessionStore.generation != generation) {
        return null;
      }
      preProdDemoSessionStore.replace(session);
      return session.token;
    } on Exception {
      return null;
    } finally {
      if (_httpClient == null) client.close();
    }
  }

  /// Records [uid] as the queue owner, first dropping any other member's queue.
  ///
  /// This is one transaction because browser tabs share the database. A second
  /// tab then sees the new owner and keeps writes that member already queued.
  /// The clear is the statement [PowerSyncDatabase.disconnectAndClear] runs,
  /// except that `0` keeps device-only tables (such as `sync_owner`) while
  /// dropping synced tables and `ps_crud` so a later member never uploads or
  /// sees the previous member's queued votes or bookmarks.
  Future<void> _claimQueue(String uid) => database.writeTransaction((tx) async {
    final owner = (await tx.getOptional('SELECT uid FROM ${syncOwnerTable.name}'))?['uid'];
    if (owner != uid) {
      if (owner != null) await tx.execute('SELECT powersync_clear(0)');
      await tx.execute('DELETE FROM ${syncOwnerTable.name}');
      await tx.execute('INSERT INTO ${syncOwnerTable.name} (id, uid) VALUES (?, ?)', [
        'owner',
        uid,
      ]);
    }
    await _drainLegacySavedPostsForOwnerTx(tx, uid);
  });

  /// Connects as [kPreProdDemoUserId] while a demo session is active, and
  /// returns to the Firebase member (or signed out) when it ends.
  void _listenDemoSessions() {
    void onChange() {
      final demo = preProdDemoSessionStore.isActive;
      final uid = demo ? kPreProdDemoUserId : _lastAuthUid;
      _pending = _pending.then((_) => _switchTo(uid));
    }

    _demoListener = onChange;
    preProdDemoSessionStore.addListener(onChange);
    // A demo session that started before this listener was attached would
    // otherwise never connect, because auth events skip while it is active.
    if (preProdDemoSessionStore.isActive) onChange();
  }

  /// Cancels auth listeners and closes the local database and HTTP client.
  Future<void> dispose() async {
    final demoListener = _demoListener;
    if (demoListener != null) {
      preProdDemoSessionStore.removeListener(demoListener);
    }
    await _authSubscription?.cancel();
    await _pending;
    await database.disconnect();
    await database.close();
    _connector?.close();
  }
}

/// Resolves the gateway and PowerSync origins for non-prod startup.
///
/// Production always returns `null` so live Belong v1 stays untouched.
/// Explicit `GATEWAY_BASE_URL` / `POWERSYNC_URL` defines win when both are
/// provided. On web, empty defines fall back to [webOrigin] when it uses HTTPS
/// or loopback HTTP so same-origin pre-prod hosts work out of the box.
RefugeSyncEndpointConfig? resolveFeatureVotesSyncEndpointConfig({
  required AppFlavor flavor,
  String gatewayBaseUrlDefine = const String.fromEnvironment('GATEWAY_BASE_URL'),
  String powerSyncUrlDefine = const String.fromEnvironment('POWERSYNC_URL'),
  Uri? webOrigin,
}) {
  if (flavor.isProduction) return null;

  final gateway = gatewayBaseUrlDefine.trim();
  final powerSync = powerSyncUrlDefine.trim();
  if (gateway.isNotEmpty || powerSync.isNotEmpty) {
    if (gateway.isEmpty || powerSync.isEmpty) return null;
    if (!isSecureSyncOrigin(gateway) || !isSecureSyncOrigin(powerSync)) return null;
    return RefugeSyncEndpointConfig(gatewayBaseUrl: gateway, powerSyncUrl: powerSync);
  }

  final origin = webOrigin ?? (kIsWeb ? Uri.base : null);
  if (origin == null || !isSecureSyncOriginUri(origin)) return null;
  final resolved = origin.origin;
  return RefugeSyncEndpointConfig(gatewayBaseUrl: resolved, powerSyncUrl: resolved);
}

/// True when non-production startup should open the shared PowerSync database.
///
/// Production always returns `false` so live Belong v1 stays locked to Firestore.
/// Any individual feature flag selecting PowerSync opens the shared database
/// without forcing other features off Firestore (#1213).
bool shouldOpenStartupPowerSyncDatabase({
  required bool isProduction,
  required BackendMode featureVotesBackendMode,
  required BackendMode savedPostsBackendMode,
  BackendMode postsBackendMode = .firestore,
  BackendMode commentsBackendMode = .firestore,
}) =>
    !isProduction &&
    (featureVotesBackendMode == .powersync ||
        savedPostsBackendMode == .powersync ||
        postsBackendMode == .powersync ||
        commentsBackendMode == .powersync);

/// Opens and connects the non-prod Feature Votes [PowerSyncDatabase].
///
/// Returns `null` when [flavor] is production, [backendMode] is Firestore,
/// or no secure sync origin is available. Failures are logged and return `null`
/// so startup degrades cleanly instead of blocking the app shell.
///
/// [authUids] emits the signed-in user ID, or `null` when signed out.
Future<FeatureVotesPowerSyncHandle?> bootstrapFeatureVotesPowerSync({
  required AppFlavor flavor,
  required BackendMode backendMode,
  bool savedPostsUploadsEnabled = kSavedPostsUploadsEnabledDefine,
  RefugeSyncEndpointConfig? endpointConfig,
  Future<String?> Function(String uid)? getIdToken,
  Stream<String?>? authUids,
  PowerSyncDatabaseOpener? openDatabase,
  FutureOr<String>? databasePath,
  http.Client? httpClient,
  Future<void> Function(PowerSyncDatabase database)? initializeDatabase,
  Duration initializeTimeout = const Duration(seconds: 10),
}) async {
  if (flavor.isProduction || backendMode != .powersync) return null;
  final endpoints = endpointConfig ?? resolveFeatureVotesSyncEndpointConfig(flavor: flavor);
  if (endpoints == null) return null;
  final uploadSavedPosts = !flavor.isProduction && savedPostsUploadsEnabled;

  PowerSyncDatabase? opened;
  SqliteDatabase? openedSqlite;
  var gaveUp = false;
  Future<PowerSyncDatabase> open() async {
    final path = await (databasePath ?? _defaultDatabasePath());
    if (gaveUp) throw StateError('Database path arrived after the startup deadline');
    final schema = _bootstrapSchemaFor(flavor, savedPostsUploadsEnabled: uploadSavedPosts);
    final PowerSyncDatabase database;
    if (openDatabase != null) {
      database = opened = openDatabase(schema: schema, path: path);
    } else {
      final sqliteDb = openedSqlite = SqliteDatabase.withFactory(
        PowerSyncDatabase.openFactory(path: path, options: powerSyncDefaultSqliteOptions),
      );
      await sqliteDb.initialize();
      if (gaveUp) throw StateError('Database initialized after the startup deadline');
      if (uploadSavedPosts) {
        await _stageLegacyLocalSavedPosts(sqliteDb);
      }
      if (gaveUp) {
        throw StateError('Legacy saved posts staging arrived after the startup deadline');
      }
      database = opened = PowerSyncDatabase.withDatabase(schema: schema, database: sqliteDb);
      openedSqlite = null;
    }
    await (initializeDatabase != null ? initializeDatabase(database) : database.initialize());
    if (uploadSavedPosts) {
      await _migrateLegacySavedPostsForCurrentOwner(database);
    }
    return database;
  }

  try {
    final database = await open().timeout(initializeTimeout);

    final handle = FeatureVotesPowerSyncHandle._(
      database: database,
      endpoints: endpoints,
      getIdToken: getIdToken ?? _defaultGetIdToken,
      httpClient: httpClient,
      demoToken: () => preProdDemoSessionStore.session?.token,
    );
    handle._listenDemoSessions();
    final uids = authUids ?? _defaultAuthUids();
    if (uids != null) handle._listen(uids);

    AppLogger.info(
      '⚡ [PowerSync] Feature Votes DB initialized '
      '(gateway=${endpoints.gatewayBaseUrl}, sync=${endpoints.powerSyncUrl})',
    );
    return handle;
  } catch (error, stack) {
    AppLogger.warning('⚠️ [PowerSync] Feature Votes bootstrap failed: $error', error, stack);
    gaveUp = true;
    // A stalled initialize can stall close too, so startup must not wait for it.
    unawaited((opened?.close() ?? openedSqlite?.close())?.catchError((_) {}));
    return null;
  }
}

const _databaseName = 'belong_feature_votes.db';
const _legacyLocalSavedPostsTable = 'ps_data_local__belong_saved_posts';
const _legacySavedPostsMigrationTable = '_legacy_saved_posts_migration';

/// Preserves pre-existing local-only `belong_saved_posts` rows before PowerSync
/// replaces the schema with the synced table and drops `ps_data_local__*`.
Future<void> _stageLegacyLocalSavedPosts(SqliteDatabase sqliteDb) =>
    sqliteDb.writeTransaction((tx) async {
      final hasLocalTable = await tx.getOptional(
        "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
        [_legacyLocalSavedPostsTable],
      );
      if (hasLocalTable == null) return;
      final hasRows = await tx.getOptional('SELECT 1 FROM $_legacyLocalSavedPostsTable LIMIT 1');
      if (hasRows == null) return;
      await tx.execute('''
        CREATE TABLE IF NOT EXISTS $_legacySavedPostsMigrationTable (
          id TEXT PRIMARY KEY,
          user_id TEXT,
          post_id TEXT,
          data TEXT,
          saved_at TEXT
        )
      ''');
      await tx.execute('''
        INSERT OR REPLACE INTO $_legacySavedPostsMigrationTable (id, user_id, post_id, data, saved_at)
        SELECT
          id,
          json_extract(data, '\$.user_id'),
          json_extract(data, '\$.post_id'),
          json_extract(data, '\$.data'),
          json_extract(data, '\$.saved_at')
        FROM $_legacyLocalSavedPostsTable
      ''');
    });

Future<void> _migrateLegacySavedPostsForCurrentOwner(PowerSyncDatabase database) async {
  final hasStaging = await database.getOptional(
    "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
    [_legacySavedPostsMigrationTable],
  );
  if (hasStaging == null) return;
  await database.writeTransaction((tx) async {
    final stillHasStaging = await tx.getOptional(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
      [_legacySavedPostsMigrationTable],
    );
    if (stillHasStaging == null) return;
    var owner = (await tx.getOptional('SELECT uid FROM ${syncOwnerTable.name}'))?['uid'] as String?;
    if (owner == null) {
      final owners = await tx.getAll(
        'SELECT DISTINCT user_id FROM $_legacySavedPostsMigrationTable '
        "WHERE user_id IS NOT NULL AND trim(user_id) != '' LIMIT 2",
      );
      if (owners.length == 1) {
        owner = (owners.single['user_id'] as String).trim();
        await tx.execute('DELETE FROM ${syncOwnerTable.name}');
        await tx.execute('INSERT INTO ${syncOwnerTable.name} (id, uid) VALUES (?, ?)', [
          'owner',
          owner,
        ]);
      }
    }
    if (owner != null) {
      await _drainLegacySavedPostsForOwnerTx(tx, owner);
    }
  });
}

Future<void> _drainLegacySavedPostsForOwnerTx(SqliteWriteContext tx, String uid) async {
  final hasStaging = await tx.getOptional(
    "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
    [_legacySavedPostsMigrationTable],
  );
  if (hasStaging == null) return;
  await tx.execute(
    '''
      INSERT OR IGNORE INTO belong_saved_posts (id, user_id, post_id, data, saved_at)
      SELECT id, user_id, post_id, data, saved_at
      FROM $_legacySavedPostsMigrationTable
      WHERE user_id = ?
    ''',
    [uid],
  );
  await tx.execute(
    'DELETE FROM $_legacySavedPostsMigrationTable '
    "WHERE user_id = ? OR user_id IS NULL OR trim(user_id) = ''",
    [uid],
  );
  final remaining = await tx.getOptional('SELECT 1 FROM $_legacySavedPostsMigrationTable LIMIT 1');
  if (remaining == null) {
    await tx.execute('DROP TABLE $_legacySavedPostsMigrationTable');
  }
}

Schema _bootstrapSchemaFor(AppFlavor flavor, {required bool savedPostsUploadsEnabled}) => Schema([
  ...refugeSyncSchemaFor(savedPostsUploadsEnabled: !flavor.isProduction && savedPostsUploadsEnabled)
      .tables,
  syncOwnerTable,
]);

/// Browsers store databases by name. Native apps need a writable directory.
Future<String> _defaultDatabasePath() async =>
    kIsWeb ? _databaseName : '${(await getApplicationSupportDirectory()).path}/$_databaseName';

Future<String?> _defaultGetIdToken(String uid) async {
  final user = FirebaseAuth.instance.currentUser;
  return user != null && user.uid == uid ? user.getIdToken() : null;
}

Stream<String?>? _defaultAuthUids() => Firebase.apps.isEmpty
    ? null
    : FirebaseAuth.instance.authStateChanges().map((user) => user?.uid);
