import 'dart:async';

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
    Object? Function()? currentMemberSession,
    Stream<Object?>? Function()? memberSessionChanges,
    PreProdDemoSessionStore? demoSessions,
    this._httpClient,
    this._clock,
  }) : _getIdToken = getIdToken ?? _firebaseIdToken,
       _currentMemberSession = currentMemberSession ?? _firebaseMemberSession,
       _memberSessionChanges =
           memberSessionChanges ??
           (getIdToken == null && currentMemberSession == null
               ? _firebaseMemberSessionChanges
               : _noMemberSessionChanges),
       _demoSessions = demoSessions ?? preProdDemoSessionStore;

  /// Origin serving `/api/auth/token` and `/api/auth/demo-token`.
  final String gatewayBaseUrl;

  final Future<String?> Function() _getIdToken;

  // Null means signed out. Equal values identify the same member session.
  final Object? Function() _currentMemberSession;
  final Stream<Object?>? Function() _memberSessionChanges;
  final PreProdDemoSessionStore _demoSessions;
  final http.Client? _httpClient;
  final DateTime Function()? _clock;

  GatewayPowerSyncConnector? _connector;
  String? _cachedMemberToken;
  DateTime? _cachedMemberExpiry;
  StreamSubscription<Object?>? _authSubscription;
  var _watchingDemo = false;
  var _initialized = false;
  Object? _memberSession;
  var _demoGeneration = 0;
  var _generation = 0;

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
      _syncSession();
      _watchSessions();
      final generation = _generation;
      final demoActive = _demoSessions.isActive;
      if (!demoActive) {
        if (_memberSession == null) return null;
        final cached = _cachedMemberToken;
        final expiry = _cachedMemberExpiry;
        if (cached != null && expiry != null && _now().add(refreshSkew).isBefore(expiry)) {
          return cached;
        }
      }
      final credentials = await connector.fetchCredentials();
      _syncSession();
      if (generation != _generation) return null;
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

  void _watchSessions() {
    if (!_watchingDemo) {
      _demoSessions.addListener(_syncSession);
      _watchingDemo = true;
    }
    if (_authSubscription == null) {
      final changes = _memberSessionChanges();
      if (changes != null) {
        final initial = _currentMemberSession();
        var firstEvent = true;
        _authSubscription = changes.listen((event) {
          if (firstEvent) {
            firstEvent = false;
            if (event == initial) return;
          }
          // Later events start a new session, even if the same member signs
          // out and back in between two calls.
          _memberSession = _currentMemberSession();
          _invalidate();
        }, onError: (Object _) => _invalidate());
      }
    }
  }

  void _syncSession() {
    final member = _currentMemberSession();
    final demoGeneration = _demoSessions.generation;
    if (!_initialized) {
      _initialized = true;
      _memberSession = member;
      _demoGeneration = demoGeneration;
    } else if (member != _memberSession || demoGeneration != _demoGeneration) {
      _memberSession = member;
      _demoGeneration = demoGeneration;
      _invalidate();
    }
  }

  void _invalidate() {
    _generation++;
    _cachedMemberToken = null;
    _cachedMemberExpiry = null;
  }

  /// Releases the HTTP client this source created and stops watching sessions.
  void close() {
    _connector?.close();
    _connector = null;
    final subscription = _authSubscription;
    _authSubscription = null;
    if (subscription != null) {
      unawaited(subscription.cancel());
    }
    if (_watchingDemo) {
      _demoSessions.removeListener(_syncSession);
      _watchingDemo = false;
    }
    _invalidate();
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

  static Object? _sessionOf(User? user) =>
      user == null ? null : (user.uid, user.metadata.lastSignInTime);

  static Object? _firebaseMemberSession() {
    if (Firebase.apps.isEmpty) return null;
    return _sessionOf(FirebaseAuth.instance.currentUser);
  }

  static Stream<Object?>? _firebaseMemberSessionChanges() {
    if (Firebase.apps.isEmpty) return null;
    return FirebaseAuth.instance.authStateChanges().map(_sessionOf);
  }

  static Stream<Object?>? _noMemberSessionChanges() => null;
}
