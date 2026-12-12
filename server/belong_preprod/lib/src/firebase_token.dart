import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import 'http_limits.dart';

/// Firebase Identity Toolkit public signing keys (JWKS).
final defaultFirebaseJwksUri = Uri.https(
  'www.googleapis.com',
  '/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com',
);

/// SHA-256 DigestInfo prefix for PKCS#1 v1.5 RSA (PointyCastle map key).
const _rs256DigestInfo = '0609608648016503040201';

/// Production RS256 DigestInfo identifier (unit tests assert against PKCS#1 SHA-256).
const firebaseRs256DigestInfo = _rs256DigestInfo;

class _JwksSnapshot {
  const _JwksSnapshot({required this.keysByKid, required this.expiresAt});

  final Map<String, RSAPublicKey> keysByKid;
  final DateTime expiresAt;
}

/// Verifies Firebase Auth ID tokens with Google's published JWKS.
///
/// Tokens are never logged. Invalid or expired tokens yield null.
class FirebaseIdTokenVerifier {
  FirebaseIdTokenVerifier({
    this.projectId = 'belongonthespectrum',
    Uri? jwksUri,
    this.httpClient,
    this.timeout = const Duration(seconds: 5),
    DateTime Function()? clock,
    this.clockSkew = const Duration(seconds: 60),
    this.minForceRefreshInterval = const Duration(seconds: 30),
    this._defaultJwksTtl = const Duration(hours: 1),
    this._minJwksTtl = const Duration(minutes: 5),
    this._maxJwksTtl = const Duration(hours: 24),
  }) : jwksUri = jwksUri ?? defaultFirebaseJwksUri,
       _clock = clock ?? DateTime.now;

  final String projectId;
  final Uri jwksUri;
  final HttpClient? httpClient;
  final Duration timeout;
  final Duration clockSkew;
  final DateTime Function() _clock;
  final Duration minForceRefreshInterval;
  final Duration _defaultJwksTtl;
  final Duration _minJwksTtl;
  final Duration _maxJwksTtl;

  Map<String, RSAPublicKey> _keysByKid = {};
  DateTime? _keysExpireAt;
  DateTime? _lastForceRefreshAt;
  Future<void>? _refreshInFlight;

  /// Notifies tests when a JWKS download body has been parsed. Do not set in production.
  void Function()? jwksParsedHookForTests;

  /// Verifies [idToken] and returns the Firebase `sub` uid, or null on refusal.
  Future<String?> verify(String idToken) async {
    try {
      final jwt = _parseSignedToken(idToken);
      if (jwt == null) return null;

      var publicKey = await _publicKeyForKid(jwt.kid, forceRefresh: false);
      publicKey ??= await _publicKeyForKid(jwt.kid, forceRefresh: true);
      if (publicKey == null) return null;
      if (!_verifyRs256(jwt.signingInputBytes, jwt.signatureBytes, publicKey)) return null;
      return _validateClaims(jwt.payload);
    } on FormatException {
      return null;
    } on TimeoutException {
      return null;
    }
  }

  String? _validateClaims(Map<String, Object?> payload) {
    final now = _clock().toUtc().millisecondsSinceEpoch ~/ 1000;
    final skew = clockSkew.inSeconds;

    final exp = _intClaim(payload['exp']);
    final iat = _intClaim(payload['iat']);
    final authTime = _intClaim(payload['auth_time']);
    if (exp == null || iat == null || authTime == null) return null;
    if (exp <= now) return null;
    if (iat > now + skew) return null;
    if (authTime > now + skew) return null;

    if (payload['aud'] != projectId) return null;
    if (payload['iss'] != 'https://securetoken.google.com/$projectId') return null;

    final sub = payload['sub'];
    if (sub is! String || sub.isEmpty || sub.length > 128) return null;
    return sub;
  }

  Future<RSAPublicKey?> _publicKeyForKid(String kid, {required bool forceRefresh}) async {
    await _ensureKeysLoaded(force: false);
    final cached = _keysByKid[kid];
    if (cached != null) return cached;
    if (!forceRefresh) return null;

    final now = _clock();
    final last = _lastForceRefreshAt;
    if (last != null && now.difference(last) < minForceRefreshInterval) {
      return _keysByKid[kid];
    }
    _lastForceRefreshAt = now;
    await _ensureKeysLoaded(force: true);
    return _keysByKid[kid];
  }

  Future<void> _ensureKeysLoaded({required bool force}) async {
    final now = _clock();
    if (!force && _keysByKid.isNotEmpty && _keysExpireAt != null && now.isBefore(_keysExpireAt!)) {
      return;
    }
    while (_refreshInFlight != null) {
      await _refreshInFlight!;
      if (!force && _keysByKid.isNotEmpty && _keysExpireAt != null && now.isBefore(_keysExpireAt!)) {
        return;
      }
      if (force) break;
    }
    if (_refreshInFlight != null) {
      await _refreshInFlight!;
      return;
    }
    final fetch = _fetchJwks();
    _refreshInFlight = fetch;
    try {
      await fetch;
    } finally {
      _refreshInFlight = null;
    }
  }

  Future<void> _fetchJwks() async {
    final owned = httpClient == null;
    final client = httpClient ?? HttpClient();
    try {
      final snapshot = await _downloadAndParseJwks(client).timeout(timeout);
      _keysByKid = snapshot.keysByKid;
      _keysExpireAt = snapshot.expiresAt;
    } on TimeoutException {
      rethrow;
    } on FormatException {
      if (_keysByKid.isEmpty) return;
      rethrow;
    } catch (_) {
      if (_keysByKid.isEmpty) rethrow;
    } finally {
      if (owned) client.close(force: true);
    }
  }

  Future<_JwksSnapshot> _downloadAndParseJwks(HttpClient client) async {
    final request = await client.getUrl(jwksUri);
    final response = await request.close();
    final text = await readUtf8BodyBounded(response);
    if (response.statusCode != 200) {
      throw const HttpException('jwks fetch failed');
    }
    final decoded = jsonDecode(text);
    if (decoded is! Map) throw const FormatException('jwks root');
    final keys = decoded['keys'];
    if (keys is! List) throw const FormatException('jwks keys');
    final parsed = <String, RSAPublicKey>{};
    for (final entry in keys) {
      if (entry is! Map) continue;
      final kty = entry['kty'];
      final kid = entry['kid'];
      final n = entry['n'];
      final e = entry['e'];
      if (kty != 'RSA' || kid is! String || kid.isEmpty || n is! String || e is! String) continue;
      try {
        parsed[kid] = rsaPublicKeyFromJwk(n, e);
      } catch (_) {
        continue;
      }
    }
    if (parsed.isEmpty) throw const FormatException('jwks empty');
    jwksParsedHookForTests?.call();
    return _JwksSnapshot(
      keysByKid: parsed,
      expiresAt: _clock().add(_ttlFromHeaders(response.headers)),
    );
  }

  Duration _ttlFromHeaders(HttpHeaders headers) {
    final cacheControl = headers.value(HttpHeaders.cacheControlHeader);
    var seconds = _defaultJwksTtl.inSeconds;
    if (cacheControl != null) {
      for (final part in cacheControl.split(',')) {
        final trimmed = part.trim().toLowerCase();
        if (trimmed.startsWith('max-age=')) {
          final parsed = int.tryParse(trimmed.substring('max-age='.length));
          if (parsed != null && parsed > 0) seconds = parsed;
          break;
        }
      }
    }
    final minS = _minJwksTtl.inSeconds;
    final maxS = _maxJwksTtl.inSeconds;
    if (seconds < minS) seconds = minS;
    if (seconds > maxS) seconds = maxS;
    return Duration(seconds: seconds);
  }
}

/// Entrypoint for callers that do not hold a shared [FirebaseIdTokenVerifier].
Future<String?> verifyFirebaseIdToken(
  String idToken, {
  String projectId = 'belongonthespectrum',
  HttpClient? client,
  Uri? jwksUri,
  Duration timeout = const Duration(seconds: 5),
  FirebaseIdTokenVerifier? verifier,
}) async {
  final active =
      verifier ??
      FirebaseIdTokenVerifier(
        projectId: projectId,
        jwksUri: jwksUri,
        httpClient: client,
        timeout: timeout,
      );
  final operation = active.verify(idToken);
  try {
    return await operation.timeout(timeout);
  } on TimeoutException {
    unawaited(operation.catchError((Object _) => null));
    return null;
  } on FormatException {
    return null;
  } catch (_) {
    return null;
  }
}

class _ParsedJwt {
  _ParsedJwt({
    required this.kid,
    required this.signingInputBytes,
    required this.signatureBytes,
    required this.payload,
  });

  final String kid;
  final List<int> signingInputBytes;
  final Uint8List signatureBytes;
  final Map<String, Object?> payload;
}

_ParsedJwt? _parseSignedToken(String idToken) {
  final token = idToken.trim();
  if (token.length < 20 || token.length > 8192 || token.contains('\n')) return null;
  final parts = token.split('.');
  if (parts.length != 3 || parts.any((part) => part.isEmpty)) return null;

  final Map<String, Object?> header;
  final Map<String, Object?> payload;
  try {
    header = _decodeJsonSegment(parts[0]);
    payload = _decodeJsonSegment(parts[1]);
  } catch (_) {
    return null;
  }

  if (header['alg'] != 'RS256') return null;
  final kid = header['kid'];
  if (kid is! String || kid.isEmpty) return null;

  Uint8List signature;
  try {
    signature = base64UrlDecode(parts[2]);
  } catch (_) {
    return null;
  }

  return _ParsedJwt(
    kid: kid,
    signingInputBytes: utf8.encode('${parts[0]}.${parts[1]}'),
    signatureBytes: signature,
    payload: payload,
  );
}

Map<String, Object?> _decodeJsonSegment(String segment) {
  final decoded = jsonDecode(utf8.decode(base64UrlDecode(segment)));
  if (decoded is! Map) throw const FormatException('segment');
  return decoded.map((key, value) => MapEntry(key.toString(), value));
}

int? _intClaim(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return null;
}

bool _verifyRs256(List<int> signingInput, Uint8List signature, RSAPublicKey publicKey) {
  if (signature.isEmpty) return false;
  try {
    final verifier = RSASigner(SHA256Digest(), _rs256DigestInfo)
      ..init(false, PublicKeyParameter<RSAPublicKey>(publicKey));
    return verifier.verifySignature(Uint8List.fromList(signingInput), RSASignature(signature));
  } catch (_) {
    return false;
  }
}

RSAPublicKey rsaPublicKeyFromJwk(String modulus, String exponent) {
  final n = decodeBigInt(base64UrlDecode(modulus));
  final e = decodeBigInt(base64UrlDecode(exponent));
  return RSAPublicKey(n, e);
}

BigInt decodeBigInt(Uint8List bytes) {
  var result = BigInt.zero;
  for (final byte in bytes) {
    result = (result << 8) | BigInt.from(byte);
  }
  return result;
}

Uint8List encodeBigInt(BigInt value) {
  if (value == BigInt.zero) return Uint8List.fromList([0]);
  var temp = value;
  final bytes = <int>[];
  while (temp > BigInt.zero) {
    bytes.insert(0, (temp & BigInt.from(0xff)).toInt());
    temp = temp >> 8;
  }
  return Uint8List.fromList(bytes);
}

String base64UrlEncodeBytes(Uint8List bytes) {
  return base64Url.encode(bytes).replaceAll('=', '');
}

Uint8List base64UrlDecode(String input) {
  var normalized = input.replaceAll('-', '+').replaceAll('_', '/');
  final padding = (4 - normalized.length % 4) % 4;
  normalized += '=' * padding;
  return base64.decode(normalized);
}

/// Signs a compact RS256 JWT for tests. Not used in production.
String signTestFirebaseIdToken({
  required RSAPrivateKey privateKey,
  required String kid,
  required Map<String, Object?> claims,
}) {
  final header = base64UrlEncodeBytes(
    utf8.encode(jsonEncode({'alg': 'RS256', 'kid': kid, 'typ': 'JWT'})),
  );
  final payload = base64UrlEncodeBytes(utf8.encode(jsonEncode(claims)));
  final signingInput = '$header.$payload';
  final signer = RSASigner(SHA256Digest(), _rs256DigestInfo)
    ..init(true, PrivateKeyParameter<RSAPrivateKey>(privateKey));
  final signature = signer.generateSignature(Uint8List.fromList(utf8.encode(signingInput)));
  final encoded = base64UrlEncodeBytes(signature.bytes);
  return '$signingInput.$encoded';
}

/// Builds JWKS JSON for a test RSA public key.
Map<String, Object?> jwkForPublicKey({
  required String kid,
  required RSAPublicKey publicKey,
}) {
  return {
    'keys': [
      {
        'kty': 'RSA',
        'kid': kid,
        'use': 'sig',
        'alg': 'RS256',
        'n': base64UrlEncodeBytes(encodeBigInt(publicKey.modulus!)),
        'e': base64UrlEncodeBytes(encodeBigInt(publicKey.exponent!)),
      },
    ],
  };
}

/// Generates a 2048-bit RSA key pair for tests.
AsymmetricKeyPair<RSAPublicKey, RSAPrivateKey> generateTestRsaKeyPair() {
  final secureRandom = FortunaRandom();
  final random = Random.secure();
  final seed = Uint8List(32);
  for (var i = 0; i < seed.length; i++) {
    seed[i] = random.nextInt(256);
  }
  secureRandom.seed(KeyParameter(seed));
  final generator = RSAKeyGenerator()..init(
    ParametersWithRandom(
      RSAKeyGeneratorParameters(BigInt.parse('65537'), 2048, 64),
      secureRandom,
    ),
  );
  final pair = generator.generateKeyPair();
  return AsymmetricKeyPair<RSAPublicKey, RSAPrivateKey>(pair.publicKey, pair.privateKey);
}