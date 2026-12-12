import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/core/preprod/belong_preprod_config.dart';

void main() {
  test('the default build does not call the preprod API', () {
    expect(BelongPreprodConfig.fromEnvironment.active, isFalse);
    expect(BelongPreprodConfig.fromEnvironment.sessionAuditUri, isNull);
  });

  test('a production flavor ignores the preprod flag', () {
    const config = BelongPreprodConfig(
      enabled: true,
      apiUrl: 'https://belong-preprod.refugesite.com',
      apiToken: 'token',
      flavorSlug: 'prod',
    );
    expect(config.active, isFalse);
    expect(config.sessionAuditUri, isNull);
  });

  test('a dev https URL is active and a public http URL is not', () {
    const dev = BelongPreprodConfig(
      enabled: true,
      apiUrl: 'https://belong-preprod.refugesite.com/ignored',
      apiToken: '',
      flavorSlug: 'dev',
    );
    expect(dev.active, isTrue);
    expect(
      dev.uri('/api/v1/dm-mirror').toString(),
      'https://belong-preprod.refugesite.com/api/v1/dm-mirror',
    );
    expect(
      dev.sessionAuditUri.toString(),
      'https://belong-preprod.refugesite.com/api/v1/session-audit',
    );

    const open = BelongPreprodConfig(
      enabled: true,
      apiUrl: 'http://example.com',
      apiToken: '',
      flavorSlug: 'dev',
    );
    expect(open.active, isFalse);

    const local = BelongPreprodConfig(
      enabled: true,
      apiUrl: 'http://127.0.0.1:8082',
      apiToken: '',
      flavorSlug: 'qa',
    );
    expect(local.active, isTrue);
  });
}
