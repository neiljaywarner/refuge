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
        ('GET', '/sync/stream') => http.Response('unauthorized', 401),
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
        ('GET', '/sync/stream') => http.Response('', 401),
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
        ('GET', '/sync/stream') => http.Response('', 401),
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
}
