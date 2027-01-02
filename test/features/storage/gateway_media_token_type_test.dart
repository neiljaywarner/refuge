import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:refuge4serverpod/src/features/storage/data/gateway_session_token.dart';
import 'package:refuge4serverpod/src/features/storage/data/gateway_storage_repository.dart';
import 'package:refuge4serverpod/src/features/auth/domain/preprod_demo_account.dart';

String _jwt(Map<String, Object?> header, Map<String, Object?> payload) {
  String part(Map<String, Object?> json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  return '${part(header)}.${part(payload)}.sig';
}

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

void main() {
  const gateway = 'https://belong-dev.refugesite.com';
  final syncJwt = _jwt({'alg': 'HS256', 'typ': 'JWT'}, {'sub': 'member-1', 'aud': 'powersync'});
  final firebaseJwt = _jwt(
    {'alg': 'RS256', 'typ': 'JWT', 'kid': 'abc'},
    {'sub': 'member-1', 'iss': 'https://securetoken.google.com/example-project'},
  );

  Future<String> upload(GatewayStorageRepository repo) => repo.uploadPostMedia(
    spaceSlug: 'general',
    bytes: Uint8List.fromList(_png),
    filename: 'a.png',
  );

  test('a PowerSync sync JWT is sent unchanged, with no exchange', () async {
    final paths = <String>[];
    String? auth;
    final repo = GatewayStorageRepository(
      gatewayBaseUrl: gateway,
      getAuthToken: () async => syncJwt,
      httpClient: MockClient((request) async {
        paths.add(request.url.path);
        auth = request.headers['Authorization'] ?? request.headers['authorization'];
        return http.Response(
          jsonEncode({'url': '$gateway/api/media/file/member-1/spaces/general/a.png'}),
          200,
        );
      }),
    );
    await upload(repo);
    expect(paths, ['/api/media/upload']);
    expect(auth, 'Bearer $syncJwt');
  });

  test('a Firebase ID token is exchanged for the sync JWT before upload', () async {
    final paths = <String>[];
    String? uploadAuth;
    final repo = GatewayStorageRepository(
      gatewayBaseUrl: gateway,
      getAuthToken: () async => firebaseJwt,
      httpClient: MockClient((request) async {
        paths.add(request.url.path);
        if (request.url.path == '/api/auth/token') {
          expect(jsonDecode(request.body), {'firebaseIdToken': firebaseJwt});
          return http.Response(jsonEncode({'token': syncJwt}), 200);
        }
        uploadAuth = request.headers['Authorization'] ?? request.headers['authorization'];
        return http.Response(
          jsonEncode({'url': '$gateway/api/media/file/member-1/spaces/general/a.png'}),
          200,
        );
      }),
    );
    await upload(repo);
    expect(paths, ['/api/auth/token', '/api/media/upload']);
    expect(uploadAuth, 'Bearer $syncJwt');
  });

  test('a Firebase token recognized by issuer is exchanged even without RS256 header', () async {
    final oddHeader = _jwt(
      {'typ': 'JWT'},
      {'iss': 'https://securetoken.google.com/example-project'},
    );
    final paths = <String>[];
    final repo = GatewayStorageRepository(
      gatewayBaseUrl: gateway,
      getAuthToken: () async => oddHeader,
      httpClient: MockClient((request) async {
        paths.add(request.url.path);
        if (request.url.path == '/api/auth/token') {
          return http.Response(jsonEncode({'token': syncJwt}), 200);
        }
        return http.Response(
          jsonEncode({'url': '$gateway/api/media/file/member-1/spaces/general/a.png'}),
          200,
        );
      }),
    );
    await upload(repo);
    expect(paths.first, '/api/auth/token');
  });

  test('a refused exchange surfaces the gateway status', () async {
    final repo = GatewayStorageRepository(
      gatewayBaseUrl: gateway,
      getAuthToken: () async => firebaseJwt,
      httpClient: MockClient((_) async => http.Response('{}', 401)),
    );
    await expectLater(
      upload(repo),
      throwsA(isA<GatewayStorageException>().having((e) => e.statusCode, 'statusCode', 401)),
    );
  });

  test('an exchange without a token is a 502', () async {
    final repo = GatewayStorageRepository(
      gatewayBaseUrl: gateway,
      getAuthToken: () async => firebaseJwt,
      httpClient: MockClient((_) async => http.Response('{}', 200)),
    );
    await expectLater(
      upload(repo),
      throwsA(isA<GatewayStorageException>().having((e) => e.statusCode, 'statusCode', 502)),
    );
  });

  test('opaque or malformed tokens are sent as-is', () async {
    for (final token in ['opaque-token', 'a.!!!.c', 'a.b', '!!.e30.sig', 'e30.!!.sig']) {
      String? auth;
      final repo = GatewayStorageRepository(
        gatewayBaseUrl: gateway,
        getAuthToken: () async => token,
        httpClient: MockClient((request) async {
          expect(request.url.path, '/api/media/upload');
          auth = request.headers['Authorization'] ?? request.headers['authorization'];
          return http.Response(
            jsonEncode({'url': '$gateway/api/media/file/member-1/spaces/general/a.png'}),
            200,
          );
        }),
      );
      await upload(repo);
      expect(auth, 'Bearer $token');
    }
  });

  test('delete also exchanges a Firebase ID token', () async {
    final paths = <String>[];
    String? deleteAuth;
    final repo = GatewayStorageRepository(
      gatewayBaseUrl: gateway,
      getAuthToken: () async => firebaseJwt,
      httpClient: MockClient((request) async {
        paths.add('${request.method} ${request.url.path}');
        if (request.url.path == '/api/auth/token') {
          return http.Response(jsonEncode({'token': syncJwt}), 200);
        }
        deleteAuth = request.headers['Authorization'] ?? request.headers['authorization'];
        return http.Response('', 204);
      }),
    );
    await repo.deleteMedia('$gateway/api/media/file/member-1/spaces/general/a.png');
    expect(paths, ['POST /api/auth/token', 'DELETE /api/media']);
    expect(deleteAuth, 'Bearer $syncJwt');
  });

  test(
    'the real session token source feeds the repository a token that needs no exchange',
    () async {
      final paths = <String>[];
      final client = MockClient((request) async {
        paths.add(request.url.path);
        if (request.url.path == '/api/auth/token') {
          return http.Response(jsonEncode({'token': syncJwt}), 200);
        }
        return http.Response(
          jsonEncode({'url': '$gateway/api/media/file/member-1/spaces/general/a.png'}),
          200,
        );
      });
      final source = RefugeGatewaySessionTokenSource(
        gatewayBaseUrl: gateway,
        getIdToken: () async => firebaseJwt,
        currentMemberSession: () => 'member-1',
        demoSessions: PreProdDemoSessionStore(),
        httpClient: client,
      );
      final repo = GatewayStorageRepository(
        gatewayBaseUrl: gateway,
        getAuthToken: source.call,
        httpClient: client,
      );
      await upload(repo);
      expect(paths, ['/api/auth/token', '/api/media/upload']);
    },
  );
}
