import 'dart:convert';
import 'dart:io';

import 'package:belong_preprod_server/belong_preprod.dart';
import 'package:belong_preprod_server/src/fcm_delivery.dart';
import 'package:belong_preprod_server/src/firebase_token.dart' show base64UrlDecode;
import 'package:belong_preprod_server/src/push_api.dart';
import 'package:belong_preprod_server/src/push_policy.dart' as policy;
import 'package:test/test.dart';

void main() {
  late MemoryBelongStore store;
  late List<Map<String, Object?>> delivered;
  late BelongHandlers handlers;
  late Set<String> claims;

  void build({bool configured = true, bool failDelivery = false}) {
    final api = PushApi(
      store: store,
      readMessage: (id, token) async => id == 'dm-1'
          ? const PushMessage(
              senderId: 'member-a',
              senderName: 'Sender',
              content: 'Stored message',
              recipientIds: ['member-a', 'member-b', 'member-c'],
            )
          : null,
      claimDelivery: (id, recipient) async => claims.add('$id/$recipient'),
      releaseDelivery: (id, recipient) async => claims.remove('$id/$recipient'),
      sender: configured
          ? (payload) async {
              delivered.add(payload);
              if (failDelivery && delivered.length == 1) {
                throw const SocketException('offline');
              }
              return true;
            }
          : null,
    );
    handlers = BelongHandlers(
      store: store,
      apiToken: 'shared-legacy-token',
      memberVerifier: (token) async => switch (token) {
        'token-a' => 'member-a',
        'token-b' => 'member-b',
        'token-c' => 'member-c',
        _ => null,
      },
      pushApi: api,
    );
  }

  Future<HandlerResult> call(String path, Object? body, {String? token = 'token-a'}) =>
      handlers.handle(
        method: 'POST',
        path: path,
        headers: {if (token != null) 'Authorization': 'Bearer $token'},
        body: body,
      );

  Future<HandlerResult> register(
    String token, {
    bool enabled = true,
    String schedule = 'twiceDaily',
    String fcmToken = 'device-token',
  }) => call(pushRegisterPath, {
    'enabled': enabled,
    'schedule': schedule,
    'fcmToken': fcmToken,
  }, token: token);

  Future<HandlerResult> send([String token = 'token-a']) =>
      call(pushDirectMessagePath, {'messageId': 'dm-1'}, token: token);

  setUp(() {
    store = MemoryBelongStore();
    delivered = [];
    claims = {};
    build();
  });

  test('both endpoints require a verified Firebase token in Authorization', () async {
    for (final path in [pushRegisterPath, pushDirectMessagePath]) {
      expect((await call(path, {}, token: null)).status, 401);
      expect((await call(path, {}, token: 'invalid')).status, 401);
      expect((await call(path, {'idToken': 'token-a'}, token: null)).status, 401);
    }
    final noVerifier = BelongHandlers(store: store, pushApi: handlers.pushApi);
    final result = await noVerifier.handle(
      method: 'POST',
      path: pushDirectMessagePath,
      headers: {'authorization': 'Bearer token-a'},
      body: {'messageId': 'dm-1'},
    );
    expect(result.status, 401);
    expect(delivered, isEmpty);
  });

  test('registration and muting affect only the authenticated member', () async {
    final first = await register('token-b', fcmToken: 'device-b');
    expect(first.status, 200);
    expect(first.body, {'ok': true, 'registered': true});
    await register('token-c', fcmToken: 'device-c');
    expect((await store.readDevice('member-b'))!.fcmToken, 'device-b');

    final spoof = await call(pushRegisterPath, {
      'uid': 'member-c',
      'enabled': false,
      'schedule': 'muted',
      'fcmToken': '',
    }, token: 'token-b');
    expect(spoof.status, 400);

    final muted = await register('token-b', schedule: 'muted', fcmToken: 'device-b');
    expect(muted.body, {'ok': true, 'registered': false});
    final device = (await store.readDevice('member-b'))!;
    expect(device.enabled, isFalse);
    expect(device.fcmToken, isEmpty);
    expect((await store.readDevice('member-c'))!.enabled, isTrue);

    final read = await handlers.handle(
      method: 'GET',
      path: pushRegisterPath,
      headers: {'authorization': 'Bearer token-c'},
    );
    expect(read.status, 405);
    expect(jsonEncode(read.body), isNot(contains('device-c')));
  });

  test('invalid registration is rejected', () async {
    for (final body in <Object?>[
      null,
      [],
      {'enabled': 'yes', 'schedule': 'twiceDaily', 'fcmToken': 'x'},
      {'enabled': true, 'schedule': 'unknown', 'fcmToken': 'x'},
      {'enabled': true, 'schedule': 'twiceDaily', 'fcmToken': 3},
      {'enabled': true, 'schedule': 'twiceDaily', 'fcmToken': 'x' * 4097},
    ]) {
      expect((await call(pushRegisterPath, body)).status, 400);
    }
  });

  test('sends stored content to opted-in recipients and deduplicates retries', () async {
    await register('token-a', fcmToken: 'sender-device');
    await register('token-b', schedule: 'immediateGentle', fcmToken: 'device-b');
    await register('token-c', fcmToken: 'device-c');

    final result = await send();
    expect(result.status, 200);
    expect(result.body['sent'], 2);
    final sent = delivered.map((p) => p['message']! as Map<String, Object?>).toList();
    expect(sent.map((m) => m['token']), ['device-b', 'device-c']);
    expect(sent.first['notification'], {
      'title': 'Belong',
      'body': 'Sender sent you a direct message: "Stored message"',
    });
    expect(sent.first['android'], policy.directMessageAndroidConfig('immediateGentle'));
    expect(sent.last['android'], policy.directMessageAndroidConfig('twiceDaily'));

    final again = await send();
    expect(again.body['sent'], 0);
    expect(delivered, hasLength(2));
  });

  test('a non-sender gets 403 and client-supplied content is rejected', () async {
    await register('token-c', fcmToken: 'device-c');
    expect((await send('token-b')).status, 403);
    final forged = await call(pushDirectMessagePath, {
      'messageId': 'dm-1',
      'body': 'forged',
      'recipientIds': ['member-c'],
    });
    expect(forged.status, 400);
    expect((await call(pushDirectMessagePath, {'messageId': '../x'})).status, 400);
    final missing = await call(pushDirectMessagePath, {'messageId': 'missing'});
    expect(missing.body, {'sent': 0, 'reason': 'message not readable'});
    expect(delivered, isEmpty);
  });

  test('disabled, muted, missing, and placeholder devices are skipped', () async {
    await register('token-b', enabled: false, fcmToken: 'device-b');
    await register('token-c', fcmToken: 'fcm_token_calm_preview');
    expect((await send()).body['sent'], 0);
    await register('token-b', schedule: 'muted');
    store.devices.remove('member-c');
    expect((await send()).body['sent'], 0);
    expect(delivered, isEmpty);
  });

  test('missing credential sends nothing and allows a later attempt', () async {
    await register('token-b');
    build(configured: false);
    final result = await send();
    expect(result.status, 200);
    expect(result.body['sent'], 0);
    expect(result.body['reason'], 'push credential is not configured');
    expect(delivered, isEmpty);

    build();
    expect((await send()).body['sent'], 1);
  });

  test('one failed recipient does not prevent delivery to another', () async {
    build(failDelivery: true);
    await register('token-b', fcmToken: 'device-b');
    await register('token-c', fcmToken: 'device-c');
    final result = await send();
    expect(result.body['sent'], 1);
    expect(result.body['failed'], 1);
    expect(delivered, hasLength(2));
    expect((await send()).body['sent'], 1);
  });

  test('policy matches decide.js and the app policy', () async {
    final cases = <Map<String, Object?>?>[
      null,
      {'enabled': false, 'schedule': 'twiceDaily', 'fcmToken': 'abc'},
      {'enabled': true, 'schedule': 'muted', 'fcmToken': 'abc'},
      {'enabled': true, 'schedule': 'immediateGentle', 'fcmToken': 'fcm_token_calm_preview'},
      {'enabled': true, 'schedule': 'twiceDaily', 'fcmToken': '  '},
      {'enabled': true, 'schedule': 'twiceDaily', 'fcmToken': 'real-device-token'},
      {'enabled': true, 'schedule': 'immediateGentle', 'fcmToken': 'real-device-token'},
    ];
    final bodies = [
      ['Sender', 'Quiet hello'],
      ['  ', ''],
      ['Sender', 'x' * 100],
    ];
    const script = r"""
const d = require('./src/decide.js');
const input = JSON.parse(require('fs').readFileSync(0, 'utf8'));
process.stdout.write(JSON.stringify({
  sends: input.cases.map(c => d.shouldSendDirectMessagePush(c)),
  bodies: input.bodies.map(b => d.directMessagePushBody(b[0], b[1])),
  channels: ['twiceDaily','morningOnly','immediateGentle','muted'].map(s => d.directMessageAndroidConfig(s)),
}));
""";
    final process = await Process.start('node', [
      '-e',
      script,
    ], workingDirectory: '../../appwrite/functions/dm-push');
    process.stdin.write(jsonEncode({'cases': cases, 'bodies': bodies}));
    await process.stdin.close();
    final output = await process.stdout.transform(utf8.decoder).join();
    expect(await process.exitCode, 0);
    final expected = jsonDecode(output) as Map<String, Object?>;
    expect([
      for (final c in cases)
        policy.shouldSendDirectMessagePush(
          enabled: c?['enabled'] == true,
          schedule: (c?['schedule'] as String?) ?? 'twiceDaily',
          fcmToken: c?['fcmToken'] as String?,
        ),
    ], expected['sends']);
    expect([for (final b in bodies) policy.directMessagePushBody(b[0], b[1])], expected['bodies']);
    expect([
      for (final s in ['twiceDaily', 'morningOnly', 'immediateGentle', 'muted'])
        policy.directMessageAndroidConfig(s),
    ], expected['channels']);

    // The Docker build context is server/belong_preprod, so the policy is copied.
    final client = File(
      '../../lib/src/features/notifications/domain/direct_message_push_policy.dart',
    ).readAsStringSync();
    for (final fragment in [
      "if (!enabled || schedule == 'muted') return false;",
      "if (token.isEmpty || token.startsWith('fcm_token_calm')) return false;",
      "bool directMessageIsQuiet(String schedule) => schedule == 'immediateGentle';",
      'sent you a direct message',
      'final short = snippet.length <= 80 ? snippet : snippet.substring(0, 80);',
    ]) {
      expect(client, contains(fragment));
    }
  });

  group('FCM service account delivery', () {
    late Directory keys;
    late String pem;
    setUpAll(() async {
      // Ephemeral key generated only for this test run.
      keys = await Directory.systemTemp.createTemp('push-test-key');
      final key = await Process.run('openssl', [
        'genpkey',
        '-algorithm',
        'RSA',
        '-pkeyopt',
        'rsa_keygen_bits:2048',
        '-out',
        '${keys.path}/private.pem',
      ]);
      expect(key.exitCode, 0);
      pem = await File('${keys.path}/private.pem').readAsString();
      final pub = await Process.run('openssl', [
        'pkey',
        '-in',
        '${keys.path}/private.pem',
        '-pubout',
        '-out',
        '${keys.path}/public.pem',
      ]);
      expect(pub.exitCode, 0);
    });
    tearDownAll(() async => keys.delete(recursive: true));

    String credential() => jsonEncode({
      'project_id': 'belongonthespectrum',
      'client_email': 'sender@example.com',
      'private_key': pem,
      'token_uri': 'https://example.invalid/token',
    });

    test('signs an OAuth assertion, caches it, refreshes it, and sends FCM v1', () async {
      var now = DateTime.utc(2026, 12, 28, 22);
      final calls = <PushHttpRequest>[];
      final fcm = FcmServiceAccountDelivery.fromJson(
        credential(),
        clock: () => now,
        transport: (request) async {
          calls.add(request);
          if (request.uri.host == 'oauth2.googleapis.com') {
            return const PushHttpResponse(200, '{"access_token":"access","expires_in":3600}');
          }
          return const PushHttpResponse(200, '{"name":"sent"}');
        },
      )!;
      expect(
        await fcm.send({
          'message': {'token': 'device'},
        }),
        isTrue,
      );
      expect(
        await fcm.send({
          'message': {'token': 'device'},
        }),
        isTrue,
      );
      expect(calls.map((c) => c.uri.toString()), [
        'https://oauth2.googleapis.com/token',
        'https://fcm.googleapis.com/v1/projects/belongonthespectrum/messages:send',
        'https://fcm.googleapis.com/v1/projects/belongonthespectrum/messages:send',
      ]);
      final form = Uri.splitQueryString(calls.first.body);
      expect(form['grant_type'], 'urn:ietf:params:oauth:grant-type:jwt-bearer');
      final parts = form['assertion']!.split('.');
      final claims = jsonDecode(utf8.decode(base64UrlDecode(parts[1]))) as Map<String, Object?>;
      expect(claims['iss'], 'sender@example.com');
      expect(claims['scope'], 'https://www.googleapis.com/auth/firebase-messaging');
      expect(claims['aud'], 'https://oauth2.googleapis.com/token');
      await File('${keys.path}/input').writeAsString('${parts[0]}.${parts[1]}');
      await File('${keys.path}/signature').writeAsBytes(base64UrlDecode(parts[2]));
      final verified = await Process.run('openssl', [
        'dgst',
        '-sha256',
        '-verify',
        '${keys.path}/public.pem',
        '-signature',
        '${keys.path}/signature',
        '${keys.path}/input',
      ]);
      expect(verified.exitCode, 0);
      expect(calls[1].headers['authorization'], 'Bearer access');

      now = now.add(const Duration(hours: 1));
      await fcm.send({
        'message': {'token': 'device'},
      });
      expect(calls.where((c) => c.uri.host == 'oauth2.googleapis.com'), hasLength(2));
    });

    test('missing or malformed credentials disable delivery', () {
      expect(FcmServiceAccountDelivery.fromJson(null), isNull);
      expect(FcmServiceAccountDelivery.fromJson(''), isNull);
      expect(FcmServiceAccountDelivery.fromJson('not json'), isNull);
      expect(FcmServiceAccountDelivery.fromJson('{"private_key":"bad"}'), isNull);
    });

    test('OAuth and FCM failures return false', () async {
      var oauthOk = false;
      final fcm = FcmServiceAccountDelivery.fromJson(
        credential(),
        transport: (request) async => request.uri.host == 'oauth2.googleapis.com' && oauthOk
            ? const PushHttpResponse(200, '{"access_token":"access","expires_in":3600}')
            : const PushHttpResponse(503, 'unavailable'),
      )!;
      expect(await fcm.send({'message': {}}), isFalse);
      oauthOk = true;
      expect(await fcm.send({'message': {}}), isFalse);
    });
  });

  test('Firestore reader uses the caller token and parses the stored message', () async {
    PushHttpRequest? seen;
    var status = 200;
    final read = firestorePushMessageReader((request) async {
      seen = request;
      return PushHttpResponse(
        status,
        jsonEncode({
          'fields': {
            'senderId': {'stringValue': 'member-a'},
            'senderName': {'stringValue': 'Sender'},
            'content': {'stringValue': 'Hello'},
            'recipientIds': {
              'arrayValue': {
                'values': [
                  {'stringValue': 'member-b'},
                ],
              },
            },
          },
        }),
      );
    });
    final message = (await read('dm-1', 'token-a'))!;
    expect(seen!.method, 'GET');
    expect(
      seen!.uri.toString(),
      'https://firestore.googleapis.com/v1/projects/belongonthespectrum/databases/(default)/documents/direct_messages/dm-1',
    );
    expect(seen!.headers['authorization'], 'Bearer token-a');
    expect(message.senderId, 'member-a');
    expect(message.recipientIds, ['member-b']);
    status = 403;
    expect(await read('dm-1', 'token-a'), isNull);
    status = 503;
    await expectLater(read('dm-1', 'token-a'), throwsA(isA<HttpException>()));
  });
}
