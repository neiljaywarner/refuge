import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';

/// Google's published x509 certificates for Firebase ID tokens.
const secureTokenCertificateUrl =
    'https://www.googleapis.com/robot/v1/metadata/x509/securetoken@system.gserviceaccount.com';

/// A Firebase ID token that passed signature and claim checks.
class const FirebaseUser(final String uid);

/// A Firebase ID token was missing, expired, or signed for another project.
class FirebaseTokenException implements Exception {
  const FirebaseTokenException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Checks a Firebase ID token with an injected certificate set.
///
/// [projectId] is the tenant's Firebase project. `aud` and `iss` must match it.
class FirebaseIdTokenVerifier {
  FirebaseIdTokenVerifier({
    required this.projectId,
    required this.certificates,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final String projectId;
  final Map<String, String> certificates;
  final DateTime Function() _clock;

  FirebaseUser verify(String token) {
    final parts = token.split('.');
    if (parts.length != 3) throw const FirebaseTokenException('malformed');
    final header = _jsonPart(parts[0]);
    if (header['alg'] != 'RS256') throw const FirebaseTokenException('badAlgorithm');
    final kid = header['kid'];
    if (kid is! String || !certificates.containsKey(kid)) {
      throw const FirebaseTokenException('unknownKey');
    }
    final publicKey = _publicKey(certificates[kid]!);
    final signingInput = utf8.encode('${parts[0]}.${parts[1]}');
    final signature = Uint8List.fromList(_b64Decode(parts[2]));
    final trusted = CryptoUtils.rsaVerify(publicKey, Uint8List.fromList(signingInput), signature);
    if (!trusted) throw const FirebaseTokenException('badSignature');
    final payload = _jsonPart(parts[1]);
    if (payload['aud'] != projectId) throw const FirebaseTokenException('badAudience');
    if (payload['iss'] != 'https://securetoken.google.com/$projectId') {
      throw const FirebaseTokenException('badIssuer');
    }
    final exp = payload['exp'];
    final now = _clock().toUtc().millisecondsSinceEpoch ~/ 1000;
    if (exp is! int || exp < now) throw const FirebaseTokenException('expired');
    final sub = payload['sub'];
    if (sub is! String || sub.isEmpty) throw const FirebaseTokenException('missingSubject');
    return FirebaseUser(sub);
  }
}

/// One process-wide copy of Google's securetoken certificates.
///
/// A request does not call Google. The map refreshes after [ttl].
class SecureTokenCertificateCache {
  SecureTokenCertificateCache({
    this.load = fetchSecureTokenCertificates,
    this.ttl = const Duration(hours: 1),
  });

  final Future<Map<String, String>> Function() load;
  final Duration ttl;
  Map<String, String>? _certificates;
  DateTime? _loadedAt;

  Future<Map<String, String>> current() async {
    final loadedAt = _loadedAt;
    final cached = _certificates;
    final fresh = loadedAt != null && DateTime.now().toUtc().difference(loadedAt) < ttl;
    if (cached != null && fresh) return cached;
    final next = await load();
    _certificates = next;
    _loadedAt = DateTime.now().toUtc();
    return next;
  }
}

/// Returns the Firebase uid, or null when the token is refused.
///
/// Certificates come from [certificates] in tests, or from [cache] in the
/// server. There is no tokeninfo call.
Future<String?> verifyFirebaseIdToken(
  String idToken, {
  required String projectId,
  SecureTokenCertificateCache? cache,
  Map<String, String>? certificates,
  DateTime Function()? clock,
}) async {
  final token = idToken.trim();
  if (token.length < 20 || token.length > 8192 || token.contains('\n')) return null;
  try {
    final keys = certificates ?? await cache?.current();
    if (keys == null || keys.isEmpty) return null;
    return FirebaseIdTokenVerifier(
      projectId: projectId,
      certificates: keys,
      clock: clock,
    ).verify(token).uid;
  } on FirebaseTokenException {
    return null;
  } catch (_) {
    return null;
  }
}

/// Loads `kid` to certificate PEM. Tests inject a stand-in on the cache.
Future<Map<String, String>> fetchSecureTokenCertificates({Uri? url, HttpClient? client}) async {
  final http = client ?? HttpClient();
  try {
    final request = await http
        .getUrl(url ?? Uri.parse(secureTokenCertificateUrl))
        .timeout(const Duration(seconds: 5));
    final response = await request.close().timeout(const Duration(seconds: 5));
    final raw = await utf8.decodeStream(response);
    if (response.statusCode != 200) {
      throw const CertificateFetchException('certificate fetch failed');
    }
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const CertificateFetchException('certificate document is not a map');
    }
    return decoded.map((key, value) => MapEntry(key.toString(), value.toString()));
  } finally {
    if (client == null) http.close(force: true);
  }
}

class CertificateFetchException implements Exception {
  const CertificateFetchException(this.message);

  final String message;

  @override
  String toString() => message;
}

RSAPublicKey _publicKey(String certificatePem) {
  final data = X509Utils.x509CertificateFromPem(certificatePem);
  final hex = data.tbsCertificate?.subjectPublicKeyInfo.bytes;
  if (hex == null || hex.isEmpty) throw const FirebaseTokenException('badCertificate');
  return CryptoUtils.rsaPublicKeyFromDERBytes(_hexBytes(hex));
}

Uint8List _hexBytes(String hex) {
  final bytes = <int>[];
  for (var i = 0; i < hex.length; i += 2) {
    bytes.add(int.parse(hex.substring(i, i + 2), radix: 16));
  }
  return Uint8List.fromList(bytes);
}

Map<String, Object?> _jsonPart(String part) {
  final decoded = jsonDecode(utf8.decode(_b64Decode(part)));
  if (decoded is! Map) throw const FirebaseTokenException('malformed');
  return decoded.map((key, value) => MapEntry(key.toString(), value));
}

List<int> _b64Decode(String value) {
  final normalized = value.padRight(value.length + ((4 - value.length % 4) % 4), '=');
  return base64Url.decode(normalized);
}
