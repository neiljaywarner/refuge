import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:powersync/powersync.dart';

/// Token exchange failed. Messages never include credential values.
class const GatewayAuthException(final int statusCode, final String message) implements Exception {
  @override
  String toString() => 'GatewayAuthException($statusCode): $message';
}

/// Uploads queued local writes through the sync gateway.
///
/// `fetchCredentials()` posts a Firebase ID token to `POST /api/auth/token`.
/// `uploadData()` drains `ps_crud` and posts `feature_votes` ops to `POST /batch`.
class GatewayPowerSyncConnector extends PowerSyncBackendConnector {
  GatewayPowerSyncConnector({
    required this.gatewayBaseUrl,
    required this.powerSyncUrl,
    required this.getIdToken,
    http.Client? httpClient,
    this.requestTimeout = const Duration(seconds: 15),
  }) : _httpClient = httpClient ?? http.Client(),
       _ownsClient = httpClient == null;

  /// Origin serving `POST /api/auth/token` and `POST /batch`.
  final String gatewayBaseUrl;

  /// Sync service origin returned as the PowerSync credentials endpoint.
  final String powerSyncUrl;

  /// Per-request HTTP timeout.
  final Duration requestTimeout;

  /// Returns the signed-in Firebase ID token, or `null` when signed out.
  final Future<String?> Function() getIdToken;
  final http.Client _httpClient;
  final bool _ownsClient;

  static const _conclusiveRejects = {400, 403, 409, 413, 422};

  Uri _endpoint(String path) {
    final trimmed = gatewayBaseUrl.endsWith('/')
        ? gatewayBaseUrl.substring(0, gatewayBaseUrl.length - 1)
        : gatewayBaseUrl;
    final suffix = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$trimmed$suffix');
  }

  @override
  Future<PowerSyncCredentials?> fetchCredentials() async {
    final idToken = (await getIdToken())?.trim();
    if (idToken == null || idToken.isEmpty) return null;

    final response = await _httpClient
        .post(
          _endpoint('/api/auth/token'),
          headers: const {'content-type': 'application/json', 'accept': 'application/json'},
          body: jsonEncode({'firebaseIdToken': idToken}),
        )
        .timeout(requestTimeout);

    if (response.statusCode != 200) {
      throw GatewayAuthException(
        response.statusCode,
        'POST /api/auth/token failed with HTTP ${response.statusCode}',
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw const GatewayAuthException(502, 'Unexpected token response shape');
    }
    final token = decoded['token'];
    if (token is! String || token.isEmpty) {
      throw const GatewayAuthException(502, 'Missing sync JWT in token response');
    }
    final user = decoded['user'];
    final userId = user is Map ? user['id'] as String? : null;
    return PowerSyncCredentials(
      endpoint: powerSyncUrl,
      token: token,
      userId: userId,
      expiresAt: PowerSyncCredentials.getExpiryDate(token),
    );
  }

  @override
  Future<void> uploadData(PowerSyncDatabase database) async {
    while (true) {
      final tx = await database.getNextCrudTransaction();
      if (tx == null) break;
      final crud = [
        for (final entry in tx.crud)
          if (entry.table == 'feature_votes')
            {'op': entry.op.toJson(), 'table': entry.table, 'id': entry.id, 'opData': entry.opData},
      ];
      if (crud.isEmpty) {
        await tx.complete();
        continue;
      }

      final credentials = await getCredentialsCached();
      if (credentials == null || credentials.token.isEmpty) {
        throw const GatewayAuthException(401, 'Not signed in for batch upload');
      }

      final response = await _httpClient
          .post(
            _endpoint('/batch'),
            headers: {
              'authorization': 'Bearer ${credentials.token}',
              'content-type': 'application/json',
              'accept': 'application/json',
            },
            body: jsonEncode({'crud': crud}),
          )
          .timeout(requestTimeout);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        await tx.complete();
        continue;
      }
      if (_conclusiveRejects.contains(response.statusCode)) {
        await tx.complete();
        continue;
      }
      if (response.statusCode == 401) invalidateCredentials();
      throw GatewayAuthException(
        response.statusCode,
        'POST /batch failed with HTTP ${response.statusCode}',
      );
    }
  }

  /// Closes the owned HTTP client, if one was created internally.
  void close() {
    if (_ownsClient) _httpClient.close();
  }
}
