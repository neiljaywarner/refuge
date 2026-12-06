import 'dart:convert';
import 'dart:io';

/// Checks a Firebase ID token with Google's public tokeninfo endpoint.
///
/// This does not use a service-account key. A refused or unreadable token
/// returns null. The token is not written to logs.
Future<String?> verifyFirebaseIdToken(
  String idToken, {
  String projectId = 'belongonthespectrum',
  HttpClient? client,
}) async {
  final token = idToken.trim();
  if (token.length < 20 || token.length > 8192 || token.contains('\n')) return null;
  final http = client ?? HttpClient();
  try {
    final uri = Uri.https('oauth2.googleapis.com', '/tokeninfo', {'id_token': token});
    final request = await http.getUrl(uri).timeout(const Duration(seconds: 5));
    final response = await request.close().timeout(const Duration(seconds: 5));
    final text = await utf8.decodeStream(response);
    if (response.statusCode != 200) return null;
    final decoded = jsonDecode(text);
    if (decoded is! Map) return null;
    if (decoded['aud'] != projectId) return null;
    final issuer = decoded['iss'];
    if (issuer != 'https://securetoken.google.com/$projectId') return null;
    final uid = decoded['sub'];
    if (uid is! String || uid.isEmpty) return null;
    return uid;
  } catch (_) {
    return null;
  } finally {
    if (client == null) http.close(force: true);
  }
}
