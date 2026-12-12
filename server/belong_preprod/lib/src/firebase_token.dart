import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'http_limits.dart';

/// Checks a Firebase ID token with Google's public tokeninfo endpoint.
///
/// This does not use a service-account key. A refused or unreadable token
/// returns null. The token is not written to logs.
///
/// [tokenInfoUri] overrides the Google endpoint in tests. Production callers
/// leave it unset. [timeout] bounds the connection, headers, and body read.
Future<String?> verifyFirebaseIdToken(
  String idToken, {
  String projectId = 'belongonthespectrum',
  HttpClient? client,
  Uri? tokenInfoUri,
  Duration timeout = const Duration(seconds: 5),
}) async {
  final token = idToken.trim();
  if (token.length < 20 || token.length > 8192 || token.contains('\n')) return null;
  final owned = client == null;
  final http = client ?? HttpClient();
  final uri = tokenInfoUri ?? Uri.https('oauth2.googleapis.com', '/tokeninfo', {'id_token': token});
  final operation = _readTokenInfo(http, uri, projectId);
  try {
    return await operation.timeout(timeout);
  } on TimeoutException {
    unawaited(operation.catchError((Object _) => null));
    return null;
  } on FormatException {
    return null;
  } catch (_) {
    return null;
  } finally {
    if (owned) http.close(force: true);
  }
}

Future<String?> _readTokenInfo(HttpClient http, Uri uri, String projectId) async {
  final request = await http.getUrl(uri);
  final response = await request.close();
  final text = await readUtf8BodyBounded(response);
  if (response.statusCode != 200) return null;
  final decoded = jsonDecode(text);
  if (decoded is! Map) return null;
  if (decoded['aud'] != projectId) return null;
  final issuer = decoded['iss'];
  if (issuer != 'https://securetoken.google.com/$projectId') return null;
  final uid = decoded['sub'];
  if (uid is! String || uid.isEmpty) return null;
  return uid;
}
