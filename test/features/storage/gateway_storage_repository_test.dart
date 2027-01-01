import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:refuge4serverpod/src/core/config/storage_backend_mode.dart';
import 'package:refuge4serverpod/src/features/storage/data/gateway_storage_repository.dart';

void main() {
  group('resolveStorageBackendMode', () {
    test('locks production to firebase even when gateway is requested', () {
      expect(
        resolveStorageBackendMode(define: 'gateway', isProduction: true),
        StorageBackendMode.firebase,
      );
    });

    test('opts non-production into gateway when define is gateway', () {
      expect(
        resolveStorageBackendMode(define: 'gateway', isProduction: false),
        StorageBackendMode.gateway,
      );
      expect(
        resolveStorageBackendMode(define: '  GATEWAY ', isProduction: false),
        StorageBackendMode.gateway,
      );
    });

    test('defaults empty or unknown values to firebase', () {
      expect(
        resolveStorageBackendMode(define: '', isProduction: false),
        StorageBackendMode.firebase,
      );
      expect(
        resolveStorageBackendMode(define: 'supabase', isProduction: false),
        StorageBackendMode.firebase,
      );
    });
  });

  group('GatewayStorageRepository', () {
    final samplePng = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 1]);

    test('refuses insecure non-loopback HTTP origin', () {
      expect(
        () => GatewayStorageRepository(
          gatewayBaseUrl: 'http://media.example.com',
          getAuthToken: () async => 'test-token',
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('allows loopback HTTP origin for local QA', () {
      final repo = GatewayStorageRepository(
        gatewayBaseUrl: 'http://127.0.0.1:8080',
        getAuthToken: () async => 'local-token',
      );
      expect(repo.gatewayBaseUrl, 'http://127.0.0.1:8080');
      repo.close();
    });

    test('uploads avatar with bearer auth and returns validated HTTPS URL', () async {
      http.Request? captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({'url': 'https://belong-dev.refugesite.com/media/avatars/u1/avatar.png'}),
          201,
          headers: {'content-type': 'application/json'},
        );
      });

      final repo = GatewayStorageRepository(
        gatewayBaseUrl: 'https://belong-dev.refugesite.com',
        getAuthToken: () async => 'secret-jwt-value',
        httpClient: client,
      );

      final url = await repo.uploadAvatar(userId: 'u1', bytes: samplePng, filename: 'avatar.png');

      expect(url, 'https://belong-dev.refugesite.com/media/avatars/u1/avatar.png');
      expect(captured?.method, 'POST');
      expect(captured?.url.path, '/api/media/upload');
      expect(captured?.headers['Authorization'], 'Bearer secret-jwt-value');

      final body = jsonDecode(captured!.body) as Map<String, Object?>;
      expect(body['category'], 'avatar');
      expect(body['path'], 'avatars/u1/avatar.png');
      expect(body['contentType'], 'image/png');
      expect(body['contentBase64'], base64Encode(samplePng));
    });

    test('rejects unsupported extension and oversized avatar before hitting network', () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      });

      final repo = GatewayStorageRepository(
        gatewayBaseUrl: 'https://belong-dev.refugesite.com',
        getAuthToken: () async => 'token',
        httpClient: client,
      );

      await expectLater(
        repo.uploadAvatar(userId: 'u1', bytes: samplePng, filename: 'bad.exe'),
        throwsA(isA<GatewayStorageException>()),
      );

      final oversized = Uint8List(GatewayStorageRepository.maxAvatarBytes + 1);
      await expectLater(
        repo.uploadAvatar(userId: 'u1', bytes: oversized, filename: 'big.png'),
        throwsA(isA<GatewayStorageException>()),
      );

      expect(calls, 0);
    });

    test('rejects path traversal and empty files before hitting network', () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      });

      final repo = GatewayStorageRepository(
        gatewayBaseUrl: 'https://belong-dev.refugesite.com',
        getAuthToken: () async => 'token',
        httpClient: client,
      );

      await expectLater(
        repo.uploadPostMedia(spaceSlug: 'general', bytes: samplePng, filename: '../evil.png'),
        throwsA(isA<GatewayStorageException>()),
      );
      await expectLater(
        repo.uploadPostMedia(spaceSlug: 'general', bytes: Uint8List(0), filename: 'empty.png'),
        throwsA(isA<GatewayStorageException>()),
      );

      expect(calls, 0);
    });

    test('surfaces HTTP 401 without leaking bearer token', () async {
      const secret = 'super-secret-bearer-token';
      final client = MockClient((_) async => http.Response('unauthorized', 401));

      final repo = GatewayStorageRepository(
        gatewayBaseUrl: 'https://belong-dev.refugesite.com',
        getAuthToken: () async => secret,
        httpClient: client,
      );

      await expectLater(
        repo.uploadAvatar(userId: 'u1', bytes: samplePng, filename: 'avatar.png'),
        throwsA(
          isA<GatewayStorageException>()
              .having((e) => e.statusCode, 'statusCode', 401)
              .having((e) => e.message, 'message', isNot(contains(secret))),
        ),
      );
    });

    test('rejects missing auth token with 401 before network call', () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      });

      final repo = GatewayStorageRepository(
        gatewayBaseUrl: 'https://belong-dev.refugesite.com',
        getAuthToken: () async => null,
        httpClient: client,
      );

      await expectLater(
        repo.uploadDiagnosticLogs(
          bytes: Uint8List.fromList(utf8.encode('log line')),
          filename: 'session.log',
        ),
        throwsA(isA<GatewayStorageException>().having((e) => e.statusCode, 'statusCode', 401)),
      );
      expect(calls, 0);
    });

    test('deletes media via authenticated DELETE /api/media?url=...', () async {
      http.Request? captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response('', 204);
      });

      final repo = GatewayStorageRepository(
        gatewayBaseUrl: 'https://belong-dev.refugesite.com',
        getAuthToken: () async => 'delete-token',
        httpClient: client,
      );

      const targetUrl = 'https://belong-dev.refugesite.com/media/avatars/u1/avatar.png';
      await repo.deleteMedia(targetUrl);

      expect(captured?.method, 'DELETE');
      expect(captured?.url.path, '/api/media');
      expect(captured?.url.queryParameters['url'], targetUrl);
      expect(captured?.headers['Authorization'], 'Bearer delete-token');
    });

    test('rejects non-HTTPS download URL returned by gateway', () async {
      final client = MockClient(
        (_) async => http.Response(jsonEncode({'url': 'http://insecure.example.com/a.png'}), 200),
      );

      final repo = GatewayStorageRepository(
        gatewayBaseUrl: 'https://belong-dev.refugesite.com',
        getAuthToken: () async => 'token',
        httpClient: client,
      );

      await expectLater(
        repo.uploadAvatar(userId: 'u1', bytes: samplePng, filename: 'avatar.png'),
        throwsA(isA<GatewayStorageException>()),
      );
    });
  });
}
