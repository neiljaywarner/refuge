import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/core/sync/feature_votes_powersync_bootstrap.dart';
import 'package:refuge4serverpod/src/features/notifications/data/direct_message_push_caller.dart';
import 'package:refuge4serverpod/src/features/notifications/domain/calm_notification_preferences.dart';

class _Client extends http.BaseClient {
  final requests = <http.Request>[];
  bool fail = false;
  int status = 200;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request as http.Request);
    if (fail) throw http.ClientException('offline');
    return http.StreamedResponse(const Stream<List<int>>.empty(), status);
  }
}

void main() {
  late _Client transport;
  late String? token;

  DirectMessagePushClient client({bool bema = false}) => DirectMessagePushClient(
    gateway: 'https://gateway.example.com',
    getIdToken: () async => token,
    client: transport,
    bema: bema,
  );

  setUp(() {
    transport = _Client();
    token = 'firebase-test-token';
  });

  const enabled = CalmNotificationPreferences(enabled: true, fcmToken: 'device-token');

  test('registers and mutes with the Firebase ID token on the gateway', () async {
    await client().register(enabled);
    await client().register(enabled.copyWith(schedule: CalmDigestSchedule.muted));
    expect(transport.requests, hasLength(2));
    for (final request in transport.requests) {
      expect(request.method, 'POST');
      expect(request.url.toString(), 'https://gateway.example.com/api/push/register');
      expect(request.headers['Authorization'], 'Bearer firebase-test-token');
      expect(request.headers['Content-Type'], startsWith('application/json'));
    }
    expect(jsonDecode(transport.requests[0].body), {
      'enabled': true,
      'schedule': 'twiceDaily',
      'fcmToken': 'device-token',
    });
    expect(jsonDecode(transport.requests[1].body), {
      'enabled': false,
      'schedule': 'muted',
      'fcmToken': '',
    });
  });

  test('sends only the stored message id', () async {
    await client().send('');
    await client().send('dm-1');
    expect(transport.requests, hasLength(1));
    expect(
      transport.requests.single.url.toString(),
      'https://gateway.example.com/api/push/direct-message',
    );
    expect(jsonDecode(transport.requests.single.body), {'messageId': 'dm-1'});
    expect(transport.requests.single.headers['Authorization'], 'Bearer firebase-test-token');
  });

  test('signed-out members and Bema do not send pushes', () async {
    token = null;
    await client().register(enabled);
    await client().send('dm-1');
    expect(transport.requests, isEmpty);
    token = 'firebase-test-token';
    await client(bema: true).register(enabled);
    await client(bema: true).send('dm-1');
    expect(transport.requests, isEmpty);
    await client(bema: true).register(const CalmNotificationPreferences());
    expect(transport.requests, hasLength(1));
  });

  test('network and HTTP failures do not fail the stored message', () async {
    transport.status = 503;
    await expectLater(client().send('dm-1'), completes);
    transport.fail = true;
    await expectLater(client().send('dm-1'), completes);
    await expectLater(client().register(enabled), completes);
  });

  test('push uses the PowerSync gateway and production has none', () {
    final origin = Uri.parse('https://gateway.example.com/messages');
    expect(
      resolveFeatureVotesSyncEndpointConfig(
        flavor: AppFlavor.dev,
        gatewayBaseUrlDefine: '',
        powerSyncUrlDefine: '',
        webOrigin: origin,
      )?.gatewayBaseUrl,
      'https://gateway.example.com',
    );
    expect(
      resolveFeatureVotesSyncEndpointConfig(flavor: AppFlavor.prod, webOrigin: origin),
      isNull,
    );
  });
}
