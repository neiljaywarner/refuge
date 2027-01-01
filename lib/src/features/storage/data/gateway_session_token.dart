import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:http/http.dart' as http;

import '../../../core/logging/app_logger.dart';
import '../../../core/sync/gateway_powersync_connector.dart';
import '../../auth/data/preprod_demo_token_client.dart';
import '../../auth/domain/preprod_demo_account.dart';

/// Supplies the gateway session JWT that PowerSync and `POST /batch` already use,
/// so media uploads to `/api/media` authenticate the same way (#1306).
///
/// A pre-prod demo session returns its gateway-minted demo JWT, renewed before
/// expiry. A signed-in member exchanges the Firebase ID token at
/// `POST /api/auth/token` for the HS256 sync JWT. Signed out returns `null`.
class RefugeGatewaySessionTokenSource {
  RefugeGatewaySessionTokenSource({
    required this.gatewayBaseUrl,
    Future<String?> Function()? getIdToken,
    PreProdDemoSessionStore? demoSessions,
    this._httpClient,
    this._clock,
  }) : _getIdToken = getIdToken ?? _firebaseIdToken,
       _demoSessions = demoSessions ?? preProdDemoSessionStore;

  /// Origin serving `POST /api/auth/token` and `POST /api/auth/demo-token`.
  final String gatewayBaseUrl;

  final Future<String?> Function() _getIdToken;
  final PreProdDemoSessionStore _demoSessions;
  final http.Client? _httpClient;
  final DateTime Function()? _clock;

  GatewayPowerSyncConnector? _connector;
  String? _cachedMemberToken;
  DateTime? _cachedMemberExpiry;

  /// Refresh a cached member JWT this long before it expires.
  static const refreshSkew = Duration(seconds: 60);

  /// Returns the current gateway session JWT, or `null` when signed out or
  /// when the gateway refuses the exchange.
  Future<String?> call() async {
    if (gatewayBaseUrl.trim().isEmpty) {
      AppLogger.warning('[Media] No media gateway URL is configured, so no upload token exists.');
      return null;
    }
    try {
      final connector = _connector ??= _buildConnector();
      final demoActive = _demoSessions.isActive;
      if (!demoActive) {
        final cached = _cachedMemberToken;
        final expiry = _cachedMemberExpiry;
        if (cached != null && expiry != null && _now().add(refreshSkew).isBefore(expiry)) {
          return cached;
        }
      }
      final credentials = await connector.fetchCredentials();
      final token = credentials?.token.trim();
      if (token == null || token.isEmpty) {
        _cachedMemberToken = null;
        _cachedMemberExpiry = null;
        return null;
      }
      if (!demoActive) {
        _cachedMemberToken = token;
        _cachedMemberExpiry = credentials?.expiresAt?.toUtc();
      }
      return token;
    } on Exception catch (error, stack) {
      AppLogger.warning('[Media] Could not get a gateway session token for upload.', error, stack);
      return null;
    }
  }

  /// Releases the HTTP client this source created.
  void close() {
    _connector?.close();
    _connector = null;
  }

  DateTime _now() => (_clock ?? DateTime.now)().toUtc();

  GatewayPowerSyncConnector _buildConnector() => GatewayPowerSyncConnector(
    gatewayBaseUrl: gatewayBaseUrl,
    powerSyncUrl: gatewayBaseUrl,
    getIdToken: _getIdToken,
    demoToken: () => _demoSessions.session?.token,
    renewDemoToken: _renewDemoSession,
    onDemoSessionExpired: _demoSessions.clear,
    demoClock: _clock,
    httpClient: _httpClient,
  );

  Future<String?> _renewDemoSession() async {
    if (!_demoSessions.isActive) return null;
    final generation = _demoSessions.generation;
    final client = PreProdDemoTokenClient(gatewayBaseUrl: gatewayBaseUrl, httpClient: _httpClient);
    try {
      final session = await client.fetchSession();
      if (!_demoSessions.isActive || _demoSessions.generation != generation) return null;
      _demoSessions.replace(session);
      return session.token;
    } on Exception {
      return null;
    } finally {
      if (_httpClient == null) client.close();
    }
  }

  static Future<String?> _firebaseIdToken() async {
    if (Firebase.apps.isEmpty) return null;
    return FirebaseAuth.instance.currentUser?.getIdToken();
  }
}
