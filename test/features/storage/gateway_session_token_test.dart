import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/core/config/storage_backend_mode.dart';
import 'package:refuge4serverpod/src/features/auth/domain/preprod_demo_account.dart';
import 'package:refuge4serverpod/src/features/storage/data/gateway_session_token.dart';
import 'package:refuge4serverpod/src/features/storage/data/gateway_storage_repository.dart';
import 'package:refuge4serverpod/src/features/storage/data/storage_repository.dart';

String _jwt({required int exp, String sub = 'member-1'}) {
  String part(Map<String, Object?> json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  return '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'sub': sub, 'aud': 'powersync', 'exp': exp})}.sig';
}

void main() {
  const gateway = 'https://belong-dev.refugesite.com';
  final now = DateTime.utc(2027, 1, 1, 12);
  final futureExp = now.add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;

  tearDown(preProdDemoSessionStore.clear);

  group('RefugeGatewaySessionTokenSource', () {
    test('exchanges the Firebase ID token for the gateway sync JWT', () async {
      final requests = <http.Request>[];
      final syncJwt = _jwt(exp: futureExp);
      final client = MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode({
            'token': syncJwt,
            'user': {'id': 'member-1'},
          }),
          200,
        );
      });
      final source = RefugeGatewaySessionTokenSource(
        gatewayBaseUrl: gateway,
        getIdToken: () async => 'firebase-id-token',
        demoSessions: PreProdDemoSessionStore(),
        httpClient: client,
        clock: () => now,
      );

      expect(await source(), syncJwt);
      expect(requests.single.url.toString(), '$gateway/api/auth/token');
      expect(jsonDecode(requests.single.body), {'firebaseIdToken': 'firebase-id-token'});

      // Cached until close to expiry: no second exchange.
      expect(await source(), syncJwt);
      expect(requests, hasLength(1));
    });

    test('returns null when signed out and never calls the gateway', () async {
      var calls = 0;
      final source = RefugeGatewaySessionTokenSource(
        gatewayBaseUrl: gateway,
        getIdToken: () async => null,
        demoSessions: PreProdDemoSessionStore(),
        httpClient: MockClient((_) async {
          calls++;
          return http.Response('{}', 200);
        }),
      );
      expect(await source(), isNull);
      expect(calls, 0);
    });

    test('returns null and logs when the gateway refuses the exchange', () async {
      final source = RefugeGatewaySessionTokenSource(
        gatewayBaseUrl: gateway,
        getIdToken: () async => 'firebase-id-token',
        demoSessions: PreProdDemoSessionStore(),
        httpClient: MockClient((_) async => http.Response('{"error":"nope"}', 401)),
      );
      expect(await source(), isNull);
    });

    test('returns null when no gateway origin is known', () async {
      final source = RefugeGatewaySessionTokenSource(
        gatewayBaseUrl: '',
        getIdToken: () async => 'firebase-id-token',
        demoSessions: PreProdDemoSessionStore(),
      );
      expect(await source(), isNull);
    });

    test('uses the demo session JWT as-is while a demo session is active', () async {
      final demoJwt = _jwt(exp: futureExp, sub: 'demo-preprod-member');
      final sessions = PreProdDemoSessionStore()
        ..start(
          PreProdDemoSession(token: demoJwt, expiresAt: now.add(const Duration(minutes: 15))),
        );
      var calls = 0;
      final source = RefugeGatewaySessionTokenSource(
        gatewayBaseUrl: gateway,
        getIdToken: () async => fail('demo sessions skip the Firebase exchange'),
        demoSessions: sessions,
        httpClient: MockClient((_) async {
          calls++;
          return http.Response('{}', 500);
        }),
        clock: () => now,
      );
      expect(await source(), demoJwt);
      expect(calls, 0);
    });

    test('renews a demo JWT that is about to expire', () async {
      final expiring = _jwt(
        exp: now.add(const Duration(seconds: 10)).millisecondsSinceEpoch ~/ 1000,
      );
      final renewed = _jwt(exp: futureExp, sub: 'demo-preprod-member');
      final sessions = PreProdDemoSessionStore()..start(PreProdDemoSession(token: expiring));
      final source = RefugeGatewaySessionTokenSource(
        gatewayBaseUrl: gateway,
        getIdToken: () async => null,
        demoSessions: sessions,
        httpClient: MockClient((request) async {
          expect(request.url.path, '/api/auth/demo-token');
          return http.Response(
            jsonEncode({'token': renewed, 'userId': 'demo-preprod-member'}),
            200,
          );
        }),
        clock: () => now,
      );
      expect(await source(), renewed);
      expect(sessions.session?.token, renewed);
    });

    test('renewal creates and closes its own client when none is injected', () async {
      final expired = _jwt(
        exp: now.subtract(const Duration(minutes: 1)).millisecondsSinceEpoch ~/ 1000,
      );
      final sessions = PreProdDemoSessionStore()..start(PreProdDemoSession(token: expired));
      final source = RefugeGatewaySessionTokenSource(
        gatewayBaseUrl: 'http://127.0.0.1:9',
        getIdToken: () async => null,
        demoSessions: sessions,
        clock: () => now,
      );
      expect(await source(), isNull);
      expect(sessions.isActive, isFalse);
      source.close();
    });

    test('a demo renewal refused by the gateway keeps an unexpired JWT', () async {
      final expiring = _jwt(
        exp: now.add(const Duration(seconds: 10)).millisecondsSinceEpoch ~/ 1000,
      );
      final sessions = PreProdDemoSessionStore()..start(PreProdDemoSession(token: expiring));
      final source = RefugeGatewaySessionTokenSource(
        gatewayBaseUrl: gateway,
        getIdToken: () async => null,
        demoSessions: sessions,
        httpClient: MockClient((_) async => http.Response('{}', 503)),
        clock: () => now,
      );
      expect(await source(), expiring);
    });
  });

  group('storageAuthTokenProvider', () {
    test('a signed-in container gets the gateway sync JWT, and uploads send it', () async {
      final syncJwt = _jwt(exp: futureExp);
      final sent = <String?>[];
      final client = MockClient((request) async {
        if (request.url.path == '/api/auth/token') {
          return http.Response(jsonEncode({'token': syncJwt}), 200);
        }
        sent.add(request.headers['Authorization'] ?? request.headers['authorization']);
        return http.Response(
          jsonEncode({'url': '$gateway/api/media/file/member-1/spaces/general/a.png'}),
          200,
        );
      });
      final source = RefugeGatewaySessionTokenSource(
        gatewayBaseUrl: gateway,
        getIdToken: () async => 'firebase-id-token',
        demoSessions: PreProdDemoSessionStore(),
        httpClient: client,
      );
      final container = ProviderContainer(
        overrides: [
          appFlavorProvider.overrideWithValue(AppFlavor.dev),
          storageBackendModeProvider.overrideWithValue(StorageBackendMode.gateway),
          mediaGatewayUrlProvider.overrideWithValue(gateway),
          storageAuthTokenProvider.overrideWithValue(source.call),
        ],
      );
      addTearDown(container.dispose);

      final token = await container.read(storageAuthTokenProvider)();
      expect(token, syncJwt);

      expect(container.read(storageRepositoryProvider), isA<GatewayStorageRepository>());
      // The provider builds its own HTTP client, so drive the real repository with
      // the provider's token callback and a fake only at HTTP.
      final repo = GatewayStorageRepository(
        gatewayBaseUrl: gateway,
        getAuthToken: container.read(storageAuthTokenProvider),
        httpClient: client,
      );
      final url = await repo.uploadPostMedia(
        spaceSlug: 'general',
        bytes: base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
        ),
        filename: 'a.png',
      );
      expect(url, startsWith('$gateway/api/media/file/'));
      expect(sent.single, 'Bearer $syncJwt');
    });

    test('default provider returns a callable token source', () async {
      final container = ProviderContainer(
        overrides: [appFlavorProvider.overrideWithValue(AppFlavor.dev)],
      );
      addTearDown(container.dispose);
      // Firebase is not initialized in unit tests, so the member is signed out.
      expect(await container.read(storageAuthTokenProvider)(), isNull);
      container.dispose();

      // With no MEDIA_GATEWAY_URL, the token source falls back to the sync gateway origin.
      final fallback = ProviderContainer(
        overrides: [
          appFlavorProvider.overrideWithValue(AppFlavor.dev),
          mediaGatewayUrlProvider.overrideWithValue(''),
        ],
      );
      expect(await fallback.read(storageAuthTokenProvider)(), isNull);
      fallback.dispose();
    });

    test('gateway mode without a media URL falls back loudly to Firebase', () {
      final container = ProviderContainer(
        overrides: [
          storageBackendModeProvider.overrideWithValue(StorageBackendMode.gateway),
          mediaGatewayUrlProvider.overrideWithValue(''),
        ],
      );
      addTearDown(container.dispose);
      expect(container.read(storageRepositoryProvider), isA<FirebaseStorageRepository>());
    });
  });
}
