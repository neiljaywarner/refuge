import 'dart:convert';

import 'package:http/http.dart' as http;

import 'stream_video_preview_config.dart';

// Public constructor names stay httpClient and readIdToken.
// ignore_for_file: prefer_initializing_formals

/// Server-minted Stream user token (#875).
///
/// [token] is a short-lived HS256 JWT. [expiresAt] is Unix seconds. The API
/// secret is never part of this value.
class const StreamMintedCallToken({required final String token, required final int expiresAt}) {
  /// Presence flags only. Never includes the JWT.
  @override
  String toString() => 'StreamMintedCallToken(expiresAt: $expiresAt)';
}

class StreamCallTokenException implements Exception {
  const StreamCallTokenException(this.message);
  final String message;

  @override
  String toString() => 'StreamCallTokenException($message)';
}

const String streamCallTokenSignInRequiredMessage = 'Sign in is required to get a call token.';

const String streamCallTokenUnavailableMessage =
    'The call token is unavailable. Try again in a moment.';

const String streamCallTokenUnconfiguredMessage =
    'Video calling is not configured on this preview yet.';

/// Fetches a Stream Video user token from a server mint.
///
/// Implementations never hold [STREAM_API_SECRET]. The Flutter client asks
/// the server, then uses the returned JWT with the public API key.
abstract class StreamCallTokenProvider {
  Future<StreamMintedCallToken> fetchToken();
  void close();
}

/// HTTP adapter that POSTs to the authenticated mint and never logs secrets.
class HttpStreamCallTokenProvider implements StreamCallTokenProvider {
  HttpStreamCallTokenProvider({
    required this.endpoint,
    required http.Client httpClient,
    required Future<String?> Function() readIdToken,
  }) : _httpClient = httpClient,
       _readIdToken = readIdToken;

  final Uri endpoint;
  final http.Client _httpClient;
  final Future<String?> Function() _readIdToken;
  bool _closed = false;

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _httpClient.close();
  }

  /// Asks [endpoint] for `{ token, expiresAt }`.
  ///
  /// The `Authorization` bearer is the Firebase ID token. A 401 means sign-in
  /// failed. A 503 means the mint has no API secret. Other failures become a
  /// generic sentence so a misconfigured body cannot leak a credential.
  @override
  Future<StreamMintedCallToken> fetchToken() async {
    if (_closed) {
      throw const StreamCallTokenException(streamCallTokenUnavailableMessage);
    }
    if (parseStreamTokenEndpoint(endpoint.toString()) == null) {
      throw const StreamCallTokenException(streamCallTokenUnavailableMessage);
    }
    final String? idToken;
    try {
      idToken = await _readIdToken();
    } catch (_) {
      throw const StreamCallTokenException(streamCallTokenUnavailableMessage);
    }
    if (idToken == null || idToken.isEmpty) {
      throw const StreamCallTokenException(streamCallTokenSignInRequiredMessage);
    }

    final http.Response response;
    try {
      response = await _httpClient.post(
        endpoint,
        headers: {'Authorization': 'Bearer $idToken', 'Content-Type': 'application/json'},
        body: jsonEncode(const <String, Object?>{}),
      );
    } catch (_) {
      throw const StreamCallTokenException(streamCallTokenUnavailableMessage);
    }

    if (response.statusCode == 401) {
      throw const StreamCallTokenException(streamCallTokenSignInRequiredMessage);
    }
    if (response.statusCode == 503) {
      throw const StreamCallTokenException(streamCallTokenUnconfiguredMessage);
    }
    if (response.statusCode != 200) {
      throw const StreamCallTokenException(streamCallTokenUnavailableMessage);
    }
    return parseStreamMintedCallToken(response.body);
  }
}

/// Reads `{ token, expiresAt }`. A body that includes a secret is refused.
StreamMintedCallToken parseStreamMintedCallToken(String body) {
  final Object? decoded;
  try {
    decoded = jsonDecode(body);
  } catch (_) {
    throw const StreamCallTokenException(streamCallTokenUnavailableMessage);
  }
  if (decoded is! Map) {
    throw const StreamCallTokenException(streamCallTokenUnavailableMessage);
  }
  if (_mapContainsSecret(decoded)) {
    throw const StreamCallTokenException(streamCallTokenUnavailableMessage);
  }
  final token = decoded['token'];
  final expiresAt = decoded['expiresAt'];
  if (token is! String || !_looksLikeUserToken(token)) {
    throw const StreamCallTokenException(streamCallTokenUnavailableMessage);
  }
  if (expiresAt is! int || expiresAt <= 0) {
    throw const StreamCallTokenException(streamCallTokenUnavailableMessage);
  }
  return StreamMintedCallToken(token: token, expiresAt: expiresAt);
}

bool _mapContainsSecret(Map<dynamic, dynamic> decoded) =>
    decoded.containsKey('apiSecret') ||
    decoded.containsKey('secret') ||
    decoded.containsKey('STREAM_API_SECRET');

bool _looksLikeUserToken(String token) {
  final parts = token.split('.');
  return parts.length == 3 && parts.every((part) => part.isNotEmpty) && !token.contains(' ');
}
