import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/core/sync/gateway_powersync_connector.dart';
import 'package:refuge4serverpod/src/features/auth/domain/preprod_demo_account.dart';

String _jwt(DateTime expiresAt) {
  String part(Map<String, Object?> json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  final header = part({'alg': 'none', 'typ': 'JWT'});
  final payload = part({
    'sub': kPreProdDemoUserId,
    'exp': expiresAt.millisecondsSinceEpoch ~/ 1000,
  });
  return '$header.$payload.sig';
}

void main() {
  final now = DateTime.utc(2026, 12, 28, 10);

  test('expired demo token is refreshed through the demo-token renewal', () async {
    final expired = _jwt(now.subtract(const Duration(minutes: 1)));
    final fresh = _jwt(now.add(const Duration(hours: 1)));
    var renewals = 0;
    final connector = GatewayPowerSyncConnector(
      gatewayBaseUrl: 'https://preprod.example.invalid',
      powerSyncUrl: 'https://preprod.example.invalid',
      getIdToken: () async => fail('demo session must not read a Firebase ID token'),
      demoToken: () => expired,
      renewDemoToken: () async {
        renewals++;
        return fresh;
      },
      demoClock: () => now,
    );
    final credentials = await connector.fetchCredentials();
    expect(renewals, 1);
    expect(credentials?.token, fresh);
    expect(credentials?.userId, kPreProdDemoUserId);
  });

  test('demo token inside the refresh skew is renewed before it expires', () async {
    final soon = _jwt(now.add(const Duration(seconds: 20)));
    final fresh = _jwt(now.add(const Duration(hours: 1)));
    final connector = GatewayPowerSyncConnector(
      gatewayBaseUrl: 'https://preprod.example.invalid',
      powerSyncUrl: 'https://preprod.example.invalid',
      getIdToken: () async => null,
      demoToken: () => soon,
      renewDemoToken: () async => fresh,
      demoClock: () => now,
    );
    final credentials = await connector.fetchCredentials();
    expect(credentials?.token, fresh);
  });

  test('expired demo token that cannot be renewed is not returned', () async {
    final expired = _jwt(now.subtract(const Duration(minutes: 1)));
    var cleared = 0;
    final connector = GatewayPowerSyncConnector(
      gatewayBaseUrl: 'https://preprod.example.invalid',
      powerSyncUrl: 'https://preprod.example.invalid',
      getIdToken: () async => fail('expired demo must not fall back to Firebase'),
      demoToken: () => expired,
      renewDemoToken: () async => null,
      onDemoSessionExpired: () => cleared++,
      demoClock: () => now,
    );
    final credentials = await connector.fetchCredentials();
    expect(credentials, isNull);
    expect(cleared, 1);
  });

  test('still-valid demo token is returned without renewal', () async {
    final valid = _jwt(now.add(const Duration(minutes: 30)));
    final connector = GatewayPowerSyncConnector(
      gatewayBaseUrl: 'https://preprod.example.invalid',
      powerSyncUrl: 'https://preprod.example.invalid',
      getIdToken: () async => fail('demo session must not read a Firebase ID token'),
      demoToken: () => valid,
      renewDemoToken: () async => fail('valid demo token must not be renewed'),
      demoClock: () => now,
    );
    final credentials = await connector.fetchCredentials();
    expect(credentials?.token, valid);
  });
}
