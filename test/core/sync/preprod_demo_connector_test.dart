import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:refuge4serverpod/src/core/sync/gateway_powersync_connector.dart';

void main() {
  test('demo session uses the minted demo token and skips /api/auth/token', () async {
    final connector = GatewayPowerSyncConnector(
      gatewayBaseUrl: 'https://preprod.example.invalid',
      powerSyncUrl: 'https://preprod.example.invalid',
      getIdToken: () async => fail('demo session must not read a Firebase ID token'),
      demoToken: () => 'demo.jwt.value',
      httpClient: MockClient((_) async => fail('demo session must not call /api/auth/token')),
    );
    final credentials = await connector.fetchCredentials();
    expect(credentials?.token, 'demo.jwt.value');
    expect(credentials?.userId, 'demo-preprod-member');
    expect(credentials?.endpoint, 'https://preprod.example.invalid');
  });

  test('without a demo token the Firebase exchange is unchanged', () async {
    final paths = <String>[];
    final connector = GatewayPowerSyncConnector(
      gatewayBaseUrl: 'https://preprod.example.invalid',
      powerSyncUrl: 'https://preprod.example.invalid',
      getIdToken: () async => 'firebase-id-token',
      demoToken: () => null,
      httpClient: MockClient((request) async {
        paths.add(request.url.path);
        return http.Response(jsonEncode({'token': 'member.jwt.value'}), 200);
      }),
    );
    final credentials = await connector.fetchCredentials();
    expect(paths, ['/api/auth/token']);
    expect(credentials?.token, 'member.jwt.value');
  });

  test('demo token is not sent to an insecure remote gateway', () async {
    final connector = GatewayPowerSyncConnector(
      gatewayBaseUrl: 'http://preprod.example.invalid',
      powerSyncUrl: 'http://preprod.example.invalid',
      getIdToken: () async => null,
      demoToken: () => 'demo.jwt.value',
      httpClient: MockClient((_) async => fail('no request expected')),
    );
    await expectLater(connector.fetchCredentials(), throwsA(isA<GatewayAuthException>()));
  });
}
