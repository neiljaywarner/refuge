import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/preprod_demo_account.dart';

/// The pre-prod gateway did not mint a demo token. Messages never include tokens.
class const PreProdDemoTokenException(final int statusCode, final String message)
    implements Exception {
  /// The gateway answered 404: `ALLOW_PREPROD_DEMO` is not enabled there.
  bool get unavailable => statusCode == 404;

  @override
  String toString() => 'PreProdDemoTokenException($statusCode): $message';
}

/// Requests a short-lived demo session from `POST /api/auth/demo-token`.
///
/// The route exists only on a pre-prod gateway started with
/// `ALLOW_PREPROD_DEMO=true`; elsewhere it answers 404. No credential is sent.
class PreProdDemoTokenClient {
  PreProdDemoTokenClient({
    required this.gatewayBaseUrl,
    http.Client? httpClient,
    this.requestTimeout = const Duration(seconds: 15),
  }) : _httpClient = httpClient ?? http.Client(),
       _ownsClient = httpClient == null;

  final String gatewayBaseUrl;
  final Duration requestTimeout;
  final http.Client _httpClient;
  final bool _ownsClient;

  Future<PreProdDemoSession> fetchSession() async {
    final base = gatewayBaseUrl.endsWith('/')
        ? gatewayBaseUrl.substring(0, gatewayBaseUrl.length - 1)
        : gatewayBaseUrl;
    final response = await _httpClient
        .post(Uri.parse('$base/api/auth/demo-token'), headers: const {'accept': 'application/json'})
        .timeout(requestTimeout);
    if (response.statusCode != 200) {
      throw PreProdDemoTokenException(
        response.statusCode,
        'POST /api/auth/demo-token failed with HTTP ${response.statusCode}',
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw const PreProdDemoTokenException(502, 'Demo token response is not JSON');
    }
    if (decoded is! Map) {
      throw const PreProdDemoTokenException(502, 'Unexpected demo token response shape');
    }
    final token = decoded['token'];
    if (token is! String || token.isEmpty) {
      throw const PreProdDemoTokenException(502, 'Missing demo token in response');
    }
    final userId = decoded['userId'];
    if (userId != null && userId != kPreProdDemoUserId) {
      throw const PreProdDemoTokenException(502, 'Demo token is not for the demo user');
    }
    return PreProdDemoSession(token: token, expiresAt: _expiry(token));
  }

  void close() {
    if (_ownsClient) _httpClient.close();
  }
}

/// Reads `exp` from a JWT payload without verifying it (the gateway verifies).
DateTime? _expiry(String jwt) {
  final parts = jwt.split('.');
  if (parts.length != 3) return null;
  try {
    final payload = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
    final exp = payload is Map ? payload['exp'] : null;
    return exp is int ? DateTime.fromMillisecondsSinceEpoch(exp * 1000, isUtc: true) : null;
  } on FormatException {
    return null;
  }
}
