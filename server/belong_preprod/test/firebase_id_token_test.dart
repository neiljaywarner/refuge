import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:belong_preprod_server/src/firebase_token.dart';
import 'package:pointycastle/export.dart';
import 'package:test/test.dart';

const _projectId = 'belongonthespectrum';

void main() {
  late AsymmetricKeyPair<RSAPublicKey, RSAPrivateKey> pair;
  late String kid;
  late TestJwksServer jwks;

  setUp(() async {
    pair = generateTestRsaKeyPair();
    kid = 'test-signing-key';
    jwks = TestJwksServer(
      keys: {kid: pair.publicKey},
      cacheMaxAgeSeconds: 3600,
    );
    await jwks.start();
  });

  tearDown(() async {
    await jwks.close();
  });

  FirebaseIdTokenVerifier verifier({DateTime Function()? clock}) {
    return FirebaseIdTokenVerifier(
      projectId: _projectId,
      jwksUri: jwks.uri,
      clock: clock ?? () => DateTime.utc(2026, 12, 12, 12),
      clockSkew: const Duration(seconds: 60),
      minForceRefreshInterval: const Duration(milliseconds: 100),
    );
  }

  int fixedNow() => DateTime.utc(2026, 12, 12, 12).millisecondsSinceEpoch ~/ 1000;

  Map<String, Object?> validClaims({int? exp, int? iat, int? authTime}) {
    final now = fixedNow();
    return {
      'aud': _projectId,
      'iss': 'https://securetoken.google.com/$_projectId',
      'sub': 'member-a',
      'exp': exp ?? now + 3600,
      'iat': iat ?? now - 60,
      'auth_time': authTime ?? now - 120,
    };
  }

  test('production RS256 DigestInfo matches PKCS#1 SHA-256', () {
    // DigestInfo DER for SHA-256 with RSA (RFC 8017); independent of production source.
    const pkcs1Sha256DigestInfo = '0609608648016503040201';
    expect(firebaseRs256DigestInfo, pkcs1Sha256DigestInfo);

    const message = 'firebase-jwt-signing-input';
    final messageBytes = utf8.encode(message);
    final productionSigner = RSASigner(SHA256Digest(), firebaseRs256DigestInfo)
      ..init(true, PrivateKeyParameter<RSAPrivateKey>(pair.privateKey));
    final signature = productionSigner.generateSignature(messageBytes).bytes;

    final pkcs1Verifier = RSASigner(SHA256Digest(), pkcs1Sha256DigestInfo)
      ..init(false, PublicKeyParameter<RSAPublicKey>(pair.publicKey));
    expect(
      pkcs1Verifier.verifySignature(messageBytes, RSASignature(signature)),
      isTrue,
      reason: 'changing production DigestInfo must break PKCS#1 SHA-256 verification',
    );
  });

  test('valid Firebase Auth ID token returns sub', () async {
    final token = signTestFirebaseIdToken(
      privateKey: pair.privateKey,
      kid: kid,
      claims: validClaims(),
    );
    final uid = await verifier().verify(token);
    expect(uid, 'member-a');
  });

  test('tampered payload returns null', () async {
    final token = signTestFirebaseIdToken(
      privateKey: pair.privateKey,
      kid: kid,
      claims: validClaims(),
    );
    final parts = token.split('.');
    final claims = jsonDecode(utf8.decode(base64UrlDecode(parts[1]))) as Map<String, Object?>;
    claims['sub'] = 'member-b';
    final tampered =
        '${parts[0]}.${base64UrlEncodeBytes(utf8.encode(jsonEncode(claims)))}.${parts[2]}';
    expect(await verifier().verify(tampered), isNull);
  });

  test('bad signature returns null', () async {
    final token = signTestFirebaseIdToken(
      privateKey: pair.privateKey,
      kid: kid,
      claims: validClaims(),
    );
    final parts = token.split('.');
    final sig = base64UrlDecode(parts[2]);
    sig[0] ^= 0xff;
    final bad = '${parts[0]}.${parts[1]}.${base64UrlEncodeBytes(sig)}';
    expect(await verifier().verify(bad), isNull);
  });

  test('expired exp returns null', () async {
    final token = signTestFirebaseIdToken(
      privateKey: pair.privateKey,
      kid: kid,
      claims: validClaims(exp: fixedNow() - 30),
    );
    expect(await verifier().verify(token), isNull);
  });

  test('future iat returns null', () async {
    final token = signTestFirebaseIdToken(
      privateKey: pair.privateKey,
      kid: kid,
      claims: validClaims(iat: fixedNow() + 120),
    );
    expect(await verifier().verify(token), isNull);
  });

  test('future auth_time returns null', () async {
    final token = signTestFirebaseIdToken(
      privateKey: pair.privateKey,
      kid: kid,
      claims: validClaims(authTime: fixedNow() + 120),
    );
    expect(await verifier().verify(token), isNull);
  });

  test('wrong aud or iss returns null', () async {
    final badAud = signTestFirebaseIdToken(
      privateKey: pair.privateKey,
      kid: kid,
      claims: {...validClaims(), 'aud': 'other-project'},
    );
    final badIss = signTestFirebaseIdToken(
      privateKey: pair.privateKey,
      kid: kid,
      claims: {...validClaims(), 'iss': 'https://securetoken.google.com/other-project'},
    );
    expect(await verifier().verify(badAud), isNull);
    expect(await verifier().verify(badIss), isNull);
  });

  test('non-RS256 alg or missing kid returns null', () async {
    final noneHeader = base64UrlEncodeBytes(
      utf8.encode(jsonEncode({'alg': 'none', 'kid': kid, 'typ': 'JWT'})),
    );
    final payload = base64UrlEncodeBytes(utf8.encode(jsonEncode(validClaims())));
    expect(await verifier().verify('$noneHeader.$payload.sig'), isNull);

    final hsHeader = base64UrlEncodeBytes(
      utf8.encode(jsonEncode({'alg': 'HS256', 'kid': kid, 'typ': 'JWT'})),
    );
    expect(await verifier().verify('$hsHeader.$payload.sig'), isNull);

    final noKidHeader = base64UrlEncodeBytes(
      utf8.encode(jsonEncode({'alg': 'RS256', 'typ': 'JWT'})),
    );
    final signed = signTestFirebaseIdToken(
      privateKey: pair.privateKey,
      kid: kid,
      claims: validClaims(),
    );
    final parts = signed.split('.');
    expect(await verifier().verify('$noKidHeader.${parts[1]}.${parts[2]}'), isNull);
  });

  test('unknown kid returns null', () async {
    final token = signTestFirebaseIdToken(
      privateKey: pair.privateKey,
      kid: 'unknown-kid',
      claims: validClaims(),
    );
    expect(await verifier().verify(token), isNull);
  });

  test('JWKS cache avoids repeat fetches', () async {
    final v = verifier();
    final token = signTestFirebaseIdToken(
      privateKey: pair.privateKey,
      kid: kid,
      claims: validClaims(),
    );
    expect(await v.verify(token), 'member-a');
    expect(await v.verify(token), 'member-a');
    expect(jwks.fetchCount, 1);
  });

  test('key rotation refreshes JWKS for a new kid', () async {
    final rotated = generateTestRsaKeyPair();
    const newKid = 'rotated-key';
    final v = verifier();
    final oldToken = signTestFirebaseIdToken(
      privateKey: pair.privateKey,
      kid: kid,
      claims: validClaims(),
    );
    expect(await v.verify(oldToken), 'member-a');

    jwks.keys = {newKid: rotated.publicKey};
    final newToken = signTestFirebaseIdToken(
      privateKey: rotated.privateKey,
      kid: newKid,
      claims: validClaims(),
    );
    expect(await v.verify(newToken), 'member-a');
    expect(jwks.fetchCount, greaterThanOrEqualTo(2));
    expect(await v.verify(oldToken), isNull);
  });

  test('rejects oversized JWKS bodies', () async {
    final slow = TestJwksServer.oversized();
    await slow.start();
    addTearDown(() => slow.close());
    final v = FirebaseIdTokenVerifier(projectId: _projectId, jwksUri: slow.uri);
    final token = signTestFirebaseIdToken(
      privateKey: pair.privateKey,
      kid: kid,
      claims: validClaims(),
    );
    expect(await v.verify(token), isNull);
    await slow.close();
  });

  test('a timed-out JWKS fetch cannot overwrite a newer cache', () async {
    final rotated = generateTestRsaKeyPair();
    const kidNew = 'jwks-new';
    const kidOld = 'jwks-old';
    final holdFirst = Completer<void>();
    final staleResponseClosed = Completer<void>();
    var jwksParseCount = 0;
    final staleDownloadParsed = Completer<void>();
    var hits = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      hits++;
      if (hits == 1) {
        await holdFirst.future;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(jwkForPublicKey(kid: kidOld, publicKey: pair.publicKey)));
        await request.response.close();
        staleResponseClosed.complete();
        return;
      }
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(jwkForPublicKey(kid: kidNew, publicKey: rotated.publicKey)));
      await request.response.close();
    });

    final client = HttpClient()..maxConnectionsPerHost = 4;
    addTearDown(() => client.close(force: true));
    final verifier = FirebaseIdTokenVerifier(
      projectId: _projectId,
      jwksUri: Uri.parse('http://127.0.0.1:${server.port}/jwks'),
      httpClient: client,
      timeout: const Duration(milliseconds: 250),
      minForceRefreshInterval: Duration.zero,
      clock: () => DateTime.utc(2026, 12, 12, 12),
    )..jwksParsedHookForTests = () {
        jwksParseCount++;
        if (jwksParseCount == 2) {
          staleDownloadParsed.complete();
        }
      };
    final tokenNew = signTestFirebaseIdToken(
      privateKey: rotated.privateKey,
      kid: kidNew,
      claims: {...validClaims(), 'sub': 'member-new'},
    );

    expect(await verifier.verify(tokenNew), isNull);
    expect(hits, 1);

    expect(await verifier.verify(tokenNew), 'member-new');
    expect(hits, 2);
    expect(jwksParseCount, 1);

    holdFirst.complete();
    await staleResponseClosed.future;
    await staleDownloadParsed.future;

    expect(await verifier.verify(tokenNew), 'member-new');
    expect(hits, 2, reason: 'stale timed-out JWKS fetch must not trigger another download');
    expect(jwksParseCount, 2);
  });

  test('returns null when JWKS fetch stalls', () async {
    final slow = TestJwksServer.stall();
    await slow.start();
    addTearDown(() => slow.close());
    final v = FirebaseIdTokenVerifier(
      projectId: _projectId,
      jwksUri: slow.uri,
      timeout: const Duration(milliseconds: 400),
    );
    final token = signTestFirebaseIdToken(
      privateKey: pair.privateKey,
      kid: kid,
      claims: validClaims(),
    );
    expect(
      await verifyFirebaseIdToken(token, verifier: v, timeout: const Duration(milliseconds: 400))
          .timeout(const Duration(seconds: 3)),
      isNull,
    );
    await slow.close();
  });
}

class TestJwksServer {
  TestJwksServer({
    required this.keys,
    this.cacheMaxAgeSeconds = 3600,
    this.oversized = false,
    this.stall = false,
  });

  factory TestJwksServer.oversized() => TestJwksServer(keys: const {}, oversized: true);

  factory TestJwksServer.stall() => TestJwksServer(keys: const {}, stall: true);

  Map<String, RSAPublicKey> keys;
  final int cacheMaxAgeSeconds;
  final bool oversized;
  final bool stall;

  HttpServer? _server;
  int fetchCount = 0;

  Uri get uri => Uri.parse('http://127.0.0.1:${_server!.port}/jwks');

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen((request) async {
      fetchCount++;
      if (stall) {
        request.response.statusCode = 200;
        request.response.write('{"keys":[');
        await request.response.flush();
        return;
      }
      if (oversized) {
        request.response.headers.contentType = ContentType.json;
        request.response.write('{"keys":[{"kty":"RSA","kid":"x","n":"');
        request.response.write('x' * 70_000);
        await request.response.close();
        return;
      }
      final merged = {
        'keys': [
          for (final entry in keys.entries)
            ...(jwkForPublicKey(kid: entry.key, publicKey: entry.value)['keys']! as List),
        ],
      };
      request.response.headers.set(HttpHeaders.cacheControlHeader, 'max-age=$cacheMaxAgeSeconds');
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(merged));
      await request.response.close();
    });
  }

  Future<void> close() async {
    await _server?.close(force: true);
    _server = null;
  }
}