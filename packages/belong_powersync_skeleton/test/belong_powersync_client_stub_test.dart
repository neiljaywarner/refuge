import 'package:belong_powersync_skeleton/belong_powersync_skeleton.dart';
import 'package:test/test.dart';

void main() {
  group('BelongPowerSyncClientStub (SKELETON)', () {
    test('constructs unconfigured when endpoint is absent', () {
      const client = BelongPowerSyncClientStub();
      expect(client.isConfigured, isFalse);
    });

    test('isConfigured when endpoint is non-empty', () {
      const client = BelongPowerSyncClientStub(
        endpoint: 'https://belong-qa.example/sync',
      );
      expect(client.isConfigured, isTrue);
    });

    test('connect fails without claiming network success', () async {
      const client = BelongPowerSyncClientStub(
        endpoint: 'https://belong-qa.example/sync',
      );
      await expectLater(client.connect(), throwsA(isA<UnsupportedError>()));
    });
  });
}
