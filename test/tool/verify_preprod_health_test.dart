import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../tool/verify_preprod_health.dart';

void main() {
  final baseUrl = Uri.parse('https://belong-dev.refugesite.com');

  test('all 4 checks pass without echoing token value', () async {
    const fakeToken = 'secret-demo-jwt-value';
    final client = MockClient(
      (request) async => switch ((request.method, request.url.path)) {
        ('GET', '/healthz') => http.Response(
          jsonEncode({'status': 'ok'}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
        ('POST', '/sync/stream') => http.Response('unauthorized', 401),
        ('POST', '/batch') => http.Response('unauthorized', 401),
        ('POST', '/api/auth/demo-token') => http.Response(
          jsonEncode({'token': fakeToken}),
          200,
          headers: {'content-type': 'application/json'},
        ),
        _ => http.Response('not found', 404),
      },
    );

    final results = await verifyPreprodHealth(baseUrl: baseUrl, client: client);
    expect(results, hasLength(4));
    expect(results.every((r) => r.ok), isTrue);
    expect(results[1].name, 'POST /sync/stream (no auth)');
    expect(results.last.detail, 'present (length=${fakeToken.length})');
    expect(results.last.detail, isNot(contains(fakeToken)));
  });

  test('fails with SPA fallback shadowing when /healthz returns 200 text/html', () async {
    final client = MockClient(
      (request) async => switch ((request.method, request.url.path)) {
        ('GET', '/healthz') => http.Response(
          '<!doctype html><html></html>',
          200,
          headers: {'content-type': 'text/html; charset=utf-8'},
        ),
        ('POST', '/sync/stream') => http.Response('', 401),
        ('POST', '/batch') => http.Response('', 401),
        ('POST', '/api/auth/demo-token') => http.Response(jsonEncode({'token': 'abc'}), 200),
        _ => http.Response('', 404),
      },
    );

    final results = await verifyPreprodHealth(baseUrl: baseUrl, client: client);
    expect(results.first.ok, isFalse);
    expect(results.first.detail, contains('SPA fallback shadowing'));
  });

  test('fails when /api/auth/demo-token returns empty token without leaking body', () async {
    const secretBody = '{"token":"","debug":"internal-secret"}';
    final client = MockClient(
      (request) async => switch ((request.method, request.url.path)) {
        ('GET', '/healthz') => http.Response(
          jsonEncode({'status': 'ok'}),
          200,
          headers: {'content-type': 'application/json'},
        ),
        ('POST', '/sync/stream') => http.Response('', 401),
        ('POST', '/batch') => http.Response('', 401),
        ('POST', '/api/auth/demo-token') => http.Response(secretBody, 200),
        _ => http.Response('', 404),
      },
    );

    final results = await verifyPreprodHealth(baseUrl: baseUrl, client: client);
    expect(results.last.ok, isFalse);
    expect(results.last.detail, 'missing or empty token field');
    expect(results.last.detail, isNot(contains('internal-secret')));
  });

  test('probes /sync/stream with POST and no auth, expecting 401', () async {
    for (final code in [401, 404, 200]) {
      final syncRequests = <http.Request>[];
      final client = MockClient((request) async {
        if (request.url.path == '/sync/stream') {
          syncRequests.add(request);
          return request.method == 'POST'
              ? http.Response('', code)
              : http.Response('PSYNC_S2002', 404);
        }
        return http.Response('', 404);
      });

      final results = await verifyPreprodHealth(baseUrl: baseUrl, client: client);
      expect(syncRequests, hasLength(1));
      final request = syncRequests.single;
      expect(request.method, 'POST');
      expect(
        request.headers.keys.map((key) => key.toLowerCase()),
        isNot(contains('authorization')),
      );
      expect(request.headers.keys.map((key) => key.toLowerCase()), isNot(contains('cookie')));
      expect(results[1].name, 'POST /sync/stream (no auth)');
      expect(results[1].statusCode, code);
      expect(results[1].ok, code == 401);
      expect(results[1].detail, code == 401 ? 'gated (401)' : 'expected HTTP 401');
    }
  });
}
