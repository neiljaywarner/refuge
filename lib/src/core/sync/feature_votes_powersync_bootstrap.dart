import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:powersync/powersync.dart';

import '../config/app_flavor.dart';
import '../config/feature_votes_backend_mode.dart';
import '../logging/app_logger.dart';
import 'feature_votes_sync_schema.dart';
import 'gateway_powersync_connector.dart';

/// Factory for opening a [PowerSyncDatabase]. Overridden in unit tests.
typedef PowerSyncDatabaseOpener = PowerSyncDatabase Function({
  required Schema schema,
  required String path,
});

/// Live non-prod PowerSync runtime handle created during app startup.
class FeatureVotesPowerSyncHandle {
  /// Creates a handle wrapping the opened [database], [connector], and optional
  /// auth-state subscription.
  FeatureVotesPowerSyncHandle({
    required this.database,
    required this.connector,
    required this.endpoints,
    StreamSubscription<User?>? authSubscription,
  }) : _authSubscription = authSubscription;

  /// Opened local PowerSync SQLite database.
  final PowerSyncDatabase database;

  /// Gateway connector attached to [database].
  final GatewayPowerSyncConnector connector;

  /// Resolved gateway and sync origins.
  final RefugeSyncEndpointConfig endpoints;

  final StreamSubscription<User?>? _authSubscription;

  /// Cancels auth listeners and closes the local database and HTTP client.
  Future<void> dispose() async {
    await _authSubscription?.cancel();
    await database.disconnect();
    await database.close();
    connector.close();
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
    if (!_isSecureOrigin(gateway) || !_isSecureOrigin(powerSync)) return null;
    return RefugeSyncEndpointConfig(gatewayBaseUrl: gateway, powerSyncUrl: powerSync);
  }

  final origin = webOrigin ?? (kIsWeb ? Uri.base : null);
  if (origin == null || !_isSecureOriginUri(origin)) return null;
  final resolved = origin.origin;
  return RefugeSyncEndpointConfig(gatewayBaseUrl: resolved, powerSyncUrl: resolved);
}

/// Opens and connects the non-prod Feature Votes [PowerSyncDatabase].
///
/// Returns `null` when [flavor] is production, [backendMode] is Firestore,
/// or no secure sync origin is available. Failures are logged and return `null`
/// so startup degrades cleanly instead of blocking the app shell.
Future<FeatureVotesPowerSyncHandle?> bootstrapFeatureVotesPowerSync({
  required AppFlavor flavor,
  required BackendMode backendMode,
  RefugeSyncEndpointConfig? endpointConfig,
  Future<String?> Function()? getIdToken,
  Stream<User?>? authStateChanges,
  PowerSyncDatabaseOpener? openDatabase,
  String databasePath = 'belong_feature_votes.db',
}) async {
  if (flavor.isProduction || backendMode != .powersync) return null;
  final endpoints = endpointConfig ?? resolveFeatureVotesSyncEndpointConfig(flavor: flavor);
  if (endpoints == null) return null;

  try {
    final opener = openDatabase ?? _defaultOpenDatabase;
    final database = opener(schema: featureVotesSyncSchema, path: databasePath);
    await database.initialize();

    final connector = GatewayPowerSyncConnector(
      gatewayBaseUrl: endpoints.gatewayBaseUrl,
      powerSyncUrl: endpoints.powerSyncUrl,
      getIdToken: getIdToken ?? _defaultGetIdToken,
    );

    unawaited(_connectSafely(database, connector));

    final authStream = authStateChanges ?? _defaultAuthStateChanges();
    final subscription = authStream?.listen((user) {
      if (user == null) {
        unawaited(_disconnectSafely(database));
      } else {
        unawaited(_connectSafely(database, connector));
      }
    });

    talker.info(
      '⚡ [PowerSync] Feature Votes DB initialized '
      '(gateway=${endpoints.gatewayBaseUrl}, sync=${endpoints.powerSyncUrl})',
    );

    return FeatureVotesPowerSyncHandle(
      database: database,
      connector: connector,
      endpoints: endpoints,
      authSubscription: subscription,
    );
  } catch (error, stack) {
    talker.warning('⚠️ [PowerSync] Feature Votes bootstrap failed: $error', error, stack);
    return null;
  }
}

PowerSyncDatabase _defaultOpenDatabase({required Schema schema, required String path}) =>
    PowerSyncDatabase(schema: schema, path: path);

Future<String?> _defaultGetIdToken() async {
  if (Firebase.apps.isEmpty) return null;
  return FirebaseAuth.instance.currentUser?.getIdToken();
}

Stream<User?>? _defaultAuthStateChanges() =>
    Firebase.apps.isEmpty ? null : FirebaseAuth.instance.authStateChanges();

Future<void> _connectSafely(PowerSyncDatabase database, GatewayPowerSyncConnector connector) async {
  try {
    await database.connect(connector: connector);
  } catch (error, stack) {
    talker.warning('⚠️ [PowerSync] Connect deferred: $error', error, stack);
  }
}

Future<void> _disconnectSafely(PowerSyncDatabase database) async {
  try {
    await database.disconnect();
  } catch (error, stack) {
    talker.warning('⚠️ [PowerSync] Disconnect warning: $error', error, stack);
  }
}

bool _isSecureOrigin(String value) {
  final uri = Uri.tryParse(value);
  return uri != null && _isSecureOriginUri(uri);
}

bool _isSecureOriginUri(Uri uri) {
  if (uri.host.isEmpty) return false;
  final host = uri.host.toLowerCase();
  final loopback = host == 'localhost' || host == '127.0.0.1' || host == '::1';
  return uri.scheme == 'https' || (uri.scheme == 'http' && loopback);
}
