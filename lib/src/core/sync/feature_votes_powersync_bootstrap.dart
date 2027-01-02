import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:powersync/powersync.dart';

import '../config/app_flavor.dart';
import '../config/feature_votes_backend_mode.dart';
import '../logging/app_logger.dart';
import '../../features/auth/data/preprod_demo_token_client.dart';
import '../../features/auth/domain/preprod_demo_account.dart';
import 'feature_votes_sync_schema.dart';
import 'gateway_powersync_connector.dart';
import 'powersync_upload_rejection.dart';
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
    required this._sharedTabDrain,
    required this._shutdownDrainTimeout,
    this._demoToken,
  });

  /// Opened local PowerSync SQLite database.
  final PowerSyncDatabase database;

  /// Resolved gateway and sync origins.
  final RefugeSyncEndpointConfig endpoints;

  final Future<String?> Function(String uid) _getIdToken;
  final http.Client? _httpClient;

  /// Whether tabs can share one sync worker, so this tab may need to drain its own queue.
  final bool _sharedTabDrain;
  StreamSubscription<String?>? _authSubscription;
  Future<void> _pending = Future.value();
  GatewayPowerSyncConnector? _connector;
  final String? Function()? _demoToken;
  String? _activeUid;
  Timer? _ownedQueueTimer;
  var _drainingOwnedQueue = false;
  Future<void>? _activeDrain;
  var _disposed = false;
  final Duration _shutdownDrainTimeout;
  final _connectors = <GatewayPowerSyncConnector>{};
  final _uploadFailures = StreamController<GatewayUploadFailure?>.broadcast();

  String? _lastAuthUid;
  VoidCallback? _demoListener;

  void _listen(Stream<String?> authUids) => _authSubscription = authUids.listen((uid) {
    _lastAuthUid = uid;
    if (preProdDemoSessionStore.isActive) return;
    _pending = _pending.then((_) => _switchTo(uid));
  });

  /// Uploads this tab's queued writes when this tab owns the shared queue.
  ///
  /// On web the shared sync worker uploads through the tab that connected first.
  /// When that tab is signed in as another member, its connector skips `/batch`,
  /// so the owning tab drains its own queue here instead of waiting forever.
  Future<void> _drainOwnedQueue() async {
    final connector = _connector;
    if (connector == null || _activeUid == null || _drainingOwnedQueue) return;
    if (_disposed) return;
    _drainingOwnedQueue = true;
    final drain = _activeDrain = () async {
      try {
        await connector.uploadOwnedQueue(database);
      } on Exception catch (error, stack) {
        // The sync worker or the next tick retries; conclusive rejections are already surfaced.
        AppLogger.warning('⚠️ [PowerSync] Owned queue drain failed: $error', error, stack);
      }
    }();
    try {
      await drain;
    } finally {
      _drainingOwnedQueue = false;
    }
  }

  /// Runs one auth change at a time so a slow disconnect cannot undo a later sign-in.
  Future<void> _switchTo(String? uid) async {
    try {
      final memberChanged = uid != _activeUid;
      _activeUid = uid;
      await database.disconnect();
      _connector?.close();
      _connector = null;
      if (memberChanged) _recordUploadFailure(null);
      if (uid == null) {
        _ownedQueueTimer?.cancel();
        _ownedQueueTimer = null;
        return;
      }
      await _claimQueue(uid);
      // Forget replaced connectors that no longer touch the database.
      for (final old in _connectors.toList()) {
        if (!old.hasActiveUploads) {
          unawaited(old.cancelUploads());
          _connectors.remove(old);
        }
      }
      final connector = _connector = GatewayPowerSyncConnector(
        gatewayBaseUrl: endpoints.gatewayBaseUrl,
        powerSyncUrl: endpoints.powerSyncUrl,
        getIdToken: () => _getIdToken(uid),
        demoToken: uid == kPreProdDemoUserId ? _demoToken : null,
        renewDemoToken: uid == kPreProdDemoUserId ? _renewDemoSession : null,
        onDemoSessionExpired: uid == kPreProdDemoUserId ? preProdDemoSessionStore.clear : null,
        httpClient: _httpClient,
        onUploadRejected: (failure) {
          _recordUploadFailure(failure);
          unawaited(
            handlePowerSyncUploadRejected(
              database,
              failure,
              demoSession: uid == kPreProdDemoUserId,
            ),
          );
        },
        onUploadConfirmed: () => _recordUploadFailure(null),
        expectedOwnerUid: uid,
      );
      _connectors.add(connector);
      await database.connect(connector: connector);
      // Writes queued before this claim or member change must not wait for a new edit:
      // the shared worker may upload through another member's connector, which skips them.
      unawaited(_drainOwnedQueue());
      if (_sharedTabDrain) {
        _ownedQueueTimer ??= Timer.periodic(
          const Duration(seconds: 1),
          (_) => unawaited(_drainOwnedQueue()),
        );
      }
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
  /// tab then sees the new owner and keeps votes that member already queued. The
  /// clear is the statement [PowerSyncDatabase.disconnectAndClear] runs, except that
  /// 0 keeps device-only tables. Bookmarks live there, stored per member.
  Future<void> _claimQueue(String uid) => database.writeTransaction((tx) async {
    final owner = (await tx.getOptional('SELECT uid FROM ${syncOwnerTable.name}'))?['uid'];
    if (owner == uid) return;
    if (owner != null) await tx.execute('SELECT powersync_clear(0)');
    await tx.execute('DELETE FROM ${syncOwnerTable.name}');
    await tx.execute('INSERT INTO ${syncOwnerTable.name} (id, uid) VALUES (?, ?)', ['owner', uid]);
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
    _disposed = true;
    _ownedQueueTimer?.cancel();
    final demoListener = _demoListener;
    if (demoListener != null) {
      preProdDemoSessionStore.removeListener(demoListener);
    }
    await _authSubscription?.cancel();
    await _pending;
    // A pending sign-in may have started the timer after the first cancellation.
    _ownedQueueTimer?.cancel();
    _ownedQueueTimer = null;
    // Give an in-flight drain a short chance to finish. Then cancel all uploads
    // and release their cross-tab locks before the database closes.
    final activeDrain = _activeDrain;
    if (activeDrain != null && _drainingOwnedQueue) {
      final deadline = Completer<void>();
      final timer = Timer(_shutdownDrainTimeout, () => deadline.complete());
      try {
        await Future.any<void>([activeDrain, deadline.future]);
      } finally {
        timer.cancel();
      }
    }
    await Future.wait([for (final connector in _connectors) connector.cancelUploads()]);
    await _activeDrain;
    await database.disconnect();
    await database.close();
    _connector?.close();
    await _uploadFailures.close();
  }

  Stream<GatewayUploadFailure?> get uploadFailures => _uploadFailures.stream;

  /// Whether the periodic shared-queue drain is running.
  @visibleForTesting
  bool get debugOwnedQueueTimerActive => _ownedQueueTimer?.isActive ?? false;

  void _recordUploadFailure(GatewayUploadFailure? failure) {
    if (!_uploadFailures.isClosed) _uploadFailures.add(failure);
    _publishUploadFailure(failure);
  }
}

/// Resolves the gateway and PowerSync origins for non-prod startup.
///
/// Production always returns `null` so live Belong v1 stays untouched.
/// Both `GATEWAY_BASE_URL` and `POWERSYNC_URL` must be explicit, valid secure
/// origins. A page host alone is not a sync stack.
RefugeSyncEndpointConfig? resolveFeatureVotesSyncEndpointConfig({
  required AppFlavor flavor,
  String gatewayBaseUrlDefine = const String.fromEnvironment('GATEWAY_BASE_URL'),
  String powerSyncUrlDefine = const String.fromEnvironment('POWERSYNC_URL'),
  Uri? webOrigin,
}) {
  if (flavor.isProduction) return null;

  final gateway = gatewayBaseUrlDefine.trim();
  final powerSync = powerSyncUrlDefine.trim();
  if (gateway.isEmpty || powerSync.isEmpty) return null;
  if (!isSecureSyncOrigin(gateway) || !isSecureSyncOrigin(powerSync)) return null;
  return RefugeSyncEndpointConfig(gatewayBaseUrl: gateway, powerSyncUrl: powerSync);
}

/// Whether startup should select PowerSync.
///
/// Only an explicit, valid gateway and PowerSync pair activates the stack.
/// An HTTPS page host is not enough.
bool powerSyncAutoBackendActive({
  required RefugeSyncEndpointConfig? endpoints,
  required bool explicitDefines,
}) => endpoints != null && explicitDefines;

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
  BackendMode savedPostsBackendMode = .firestore,
  RefugeSyncEndpointConfig? endpointConfig,
  Future<String?> Function(String uid)? getIdToken,
  Stream<String?>? authUids,
  PowerSyncDatabaseOpener? openDatabase,
  FutureOr<String>? databasePath,
  http.Client? httpClient,
  bool sharedTabDrain = kIsWeb,
  Future<void> Function(PowerSyncDatabase database)? initializeDatabase,
  Duration initializeTimeout = const Duration(seconds: 10),
  Duration shutdownDrainTimeout = const Duration(seconds: 5),
}) async {
  if (flavor.isProduction || (backendMode != .powersync && savedPostsBackendMode != .powersync)) {
    return null;
  }
  final endpoints = endpointConfig ?? resolveFeatureVotesSyncEndpointConfig(flavor: flavor);
  if (endpoints == null) return null;

  PowerSyncDatabase? opened;
  var gaveUp = false;
  Future<PowerSyncDatabase> open() async {
    final path = await (databasePath ?? _defaultDatabasePath());
    if (gaveUp) throw StateError('Database path arrived after the startup deadline');
    final database = opened = (openDatabase ?? _defaultOpenDatabase)(
      schema: _bootstrapSchemaFor(flavor: flavor, savedPostsBackendMode: savedPostsBackendMode),
      path: path,
    );
    await (initializeDatabase != null ? initializeDatabase(database) : database.initialize());
    return database;
  }

  try {
    final database = await open().timeout(initializeTimeout);

    final handle = FeatureVotesPowerSyncHandle._(
      database: database,
      endpoints: endpoints,
      getIdToken: getIdToken ?? _defaultGetIdToken,
      httpClient: httpClient,
      sharedTabDrain: sharedTabDrain,
      shutdownDrainTimeout: shutdownDrainTimeout,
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
    unawaited(opened?.close().catchError((_) {}));
    return null;
  }
}

/// Latest terminal Feature Votes upload outcome reported by the live connector.
///
/// A [GatewayUploadFailure] is a terminal `/batch` refusal; `null` is a later
/// confirmed 2xx delivery. [featureVotesUploadFailureChanges] lets the vote
/// failure provider follow it, because startup runs before any provider exists.
GatewayUploadFailure? latestFeatureVotesUploadFailure;

/// Broadcasts [latestFeatureVotesUploadFailure] whenever it changes.
final featureVotesUploadFailureChanges = StreamController<GatewayUploadFailure?>.broadcast();

void _publishUploadFailure(GatewayUploadFailure? failure) {
  latestFeatureVotesUploadFailure = failure;
  featureVotesUploadFailureChanges.add(failure);
}

const _databaseName = 'belong_feature_votes.db';

/// Startup schema. `belong_saved_posts` is synced only when pre-prod Saved Posts
/// runs on PowerSync, so bookmarks upload and sync back across browsers.
Schema _bootstrapSchemaFor({
  required AppFlavor flavor,
  required BackendMode savedPostsBackendMode,
}) => Schema([
  ...refugeSyncSchemaFor(
    savedPostsUploadsEnabled: savedPostsUploadsEnabledFor(
      isProduction: flavor.isProduction,
      savedPostsBackendMode: savedPostsBackendMode,
    ),
  ).tables,
  syncOwnerTable,
]);

/// Browsers store databases by name. Native apps need a writable directory.
Future<String> _defaultDatabasePath() async =>
    kIsWeb ? _databaseName : '${(await getApplicationSupportDirectory()).path}/$_databaseName';

PowerSyncDatabase _defaultOpenDatabase({required Schema schema, required String path}) =>
    PowerSyncDatabase(schema: schema, path: path);

Future<String?> _defaultGetIdToken(String uid) async {
  final user = FirebaseAuth.instance.currentUser;
  return user != null && user.uid == uid ? user.getIdToken() : null;
}

Stream<String?>? _defaultAuthUids() => Firebase.apps.isEmpty
    ? null
    : FirebaseAuth.instance.authStateChanges().map((user) => user?.uid);
