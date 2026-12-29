import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:refuge4serverpod/src/core/sync/gateway_powersync_connector.dart';
import 'package:refuge4serverpod/src/core/sync/secure_origin.dart';

const _idToken = 'member-id-token-value';

GatewayPowerSyncConnector _connector(String gatewayBaseUrl, {void Function()? onRequest}) =>
    GatewayPowerSyncConnector(
      gatewayBaseUrl: gatewayBaseUrl,
      powerSyncUrl: 'https://sync.example.test',
      getIdToken: () async => _idToken,
      httpClient: MockClient((request) async {
        onRequest?.call();
        return http.Response(jsonEncode({'token': 'sync-jwt'}), 200);
      }),
    );

void main() {
  group('isSecureSyncOrigin', () {
    test('accepts HTTPS origins', () {
      expect(isSecureSyncOrigin('https://gateway.example.test'), isTrue);
      expect(isSecureSyncOrigin('https://gateway.example.test/base'), isTrue);
      expect(isSecureSyncOrigin('HTTPS://Gateway.Example.Test'), isTrue);
    });

    test('accepts loopback HTTP origins', () {
      expect(isSecureSyncOrigin('http://localhost:8080'), isTrue);
      expect(isSecureSyncOrigin('http://127.0.0.1:8080'), isTrue);
      expect(isSecureSyncOrigin('http://[::1]:8080'), isTrue);
      expect(isSecureSyncOrigin('http://LOCALHOST'), isTrue);
    });

    test('rejects remote HTTP origins', () {
      expect(isSecureSyncOrigin('http://gateway.example.test'), isFalse);
      expect(isSecureSyncOrigin('http://localhost.example.test'), isFalse);
    });

    test('rejects malformed input and origins without a host', () {
      expect(isSecureSyncOrigin('http://[::1'), isFalse);
      expect(isSecureSyncOrigin(''), isFalse);
      expect(isSecureSyncOrigin('not a url'), isFalse);
      expect(isSecureSyncOrigin('https:'), isFalse);
      expect(isSecureSyncOrigin('ftp://localhost'), isFalse);
    });
  });

  group('GatewayPowerSyncConnector secure gateway', () {
    test('loopback HTTP gateways still exchange credentials', () async {
      var calls = 0;
      final connector = _connector('http://localhost:8080', onRequest: () => calls++);
      expect(await connector.fetchCredentials(), isNotNull);
      expect(calls, 1);
    });

    test('a malformed gateway origin fails with GatewayAuthException', () async {
      final connector = _connector(
        'http://[::1',
        onRequest: () => fail('malformed gateway must not receive credentials'),
      );
      await expectLater(
        connector.fetchCredentials(),
        throwsA(
          isA<GatewayAuthException>().having(
            (error) => error.toString(),
            'message',
            allOf(contains('HTTPS'), isNot(contains(_idToken))),
          ),
        ),
      );
    });
  });
}
