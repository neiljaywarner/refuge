import 'package:belong_preprod_server/belong_preprod.dart';
import 'package:test/test.dart';

DateTime _clock() => DateTime.utc(2026, 12, 6, 18);

void main() {
  BelongHandlers handlers({
    String apiToken = '',
    String backupToken = 'backup-token',
    bool canSendPush = false,
    PushSender? pushSender,
    Future<({int number, String htmlUrl})?> Function(FeedbackNote note)? issueFiler,
  }) {
    return BelongHandlers(
      store: MemoryBelongStore(),
      apiToken: apiToken,
      backupToken: backupToken,
      canSendPush: canSendPush,
      pushSender: pushSender,
      issueFiler: issueFiler,
      clock: _clock,
      idFactory: () => 'id-1',
    );
  }

  Map<String, Object?> messageBody() => {
    'message': {
      'id': 'dm-1',
      'threadId': 'thread-1',
      'senderId': 'member-a',
      'senderName': 'Fellow Member',
      'recipientIds': ['member-b'],
      'recipientNames': ['Sarah K.'],
      'participantIds': ['member-a', 'member-b'],
      'subject': '',
      'content': 'Hello from the preprod mirror',
      'sentAt': '2026-12-06T18:00:00.000Z',
    },
  };

  test('status names the belong tenant', () async {
    final result = await handlers().handle(method: 'GET', path: '/status');
    expect(result.status, 200);
    expect(result.body['tenant'], 'belong');
    expect(result.body['auth'], 'open');
  });

  test('api token is required when configured', () async {
    final api = handlers(apiToken: 'preprod-token');
    final refused = await api.handle(
      method: 'POST',
      path: '/api/v1/dm-mirror',
      body: messageBody(),
    );
    expect(refused.status, 401);
    final accepted = await api.handle(
      method: 'POST',
      path: '/api/v1/dm-mirror',
      headers: {'X-Belong-Preprod-Token': 'preprod-token'},
      body: messageBody(),
    );
    expect(accepted.status, 200);
    expect(accepted.body['mirrored'], isTrue);
  });

  test('mirror then mailbox returns the spare copy', () async {
    final api = handlers();
    await api.handle(method: 'POST', path: '/api/v1/dm-mirror', body: messageBody());
    final mailbox = await api.handle(
      method: 'GET',
      path: '/api/v1/mailbox',
      query: {'participantId': 'member-b'},
    );
    expect(mailbox.status, 200);
    final messages = mailbox.body['messages'] as List;
    expect(messages, hasLength(1));
    expect((messages.single as Map)['content'], 'Hello from the preprod mirror');
  });

  test('push register and send follow the opt-in rule', () async {
    final sent = <String>[];
    final api = handlers(
      canSendPush: true,
      pushSender:
          ({
            required String token,
            required String body,
            required bool quiet,
            required String schedule,
          }) async {
            sent.add(token);
            return true;
          },
    );
    await api.handle(method: 'POST', path: '/api/v1/dm-mirror', body: messageBody());
    final registered = await api.handle(
      method: 'POST',
      path: '/api/v1/dm-push',
      body: {
        'action': 'register',
        'memberId': 'member-b',
        'enabled': true,
        'schedule': 'immediate',
        'fcmToken': 'device-token-1',
      },
    );
    expect(registered.body['registered'], isTrue);

    final muted = await api.handle(
      method: 'POST',
      path: '/api/v1/dm-push',
      body: {
        'action': 'register',
        'memberId': 'member-c',
        'enabled': true,
        'schedule': 'muted',
        'fcmToken': 'device-token-2',
      },
    );
    expect(muted.body['registered'], isFalse);

    final result = await api.handle(
      method: 'POST',
      path: '/api/v1/dm-push',
      body: {'action': 'send', 'memberId': 'member-a', 'messageId': 'dm-1'},
    );
    expect(result.body['sent'], 1);
    expect(sent, ['device-token-1']);
  });

  test('push without a credential is queued and not marked sent', () async {
    final api = handlers();
    await api.handle(method: 'POST', path: '/api/v1/dm-mirror', body: messageBody());
    await api.handle(
      method: 'POST',
      path: '/api/v1/dm-push',
      body: {
        'action': 'register',
        'memberId': 'member-b',
        'enabled': true,
        'schedule': 'immediateGentle',
        'fcmToken': 'device-token-1',
      },
    );
    final result = await api.handle(
      method: 'POST',
      path: '/api/v1/dm-push',
      body: {'action': 'send', 'memberId': 'member-a', 'messageId': 'dm-1'},
    );
    expect(result.body['sent'], 0);
    expect(result.body['queued'], 1);
    expect(result.body['reason'], 'push credential is not configured');
    final store = api.store as MemoryBelongStore;
    expect(store.outbox.single['status'], 'queued');
    expect(store.outbox.single['quiet'], isTrue);
  });

  test('placeholder push tokens are never delivered', () {
    const device = PushDevice(
      memberId: 'member-b',
      enabled: true,
      schedule: 'immediate',
      fcmToken: 'fcm_token_calm_placeholder',
    );
    expect(shouldSendDirectMessagePush(device), isFalse);
    final shade = directMessagePushBody(senderName: '', content: 'A' * 90);
    expect(shade, startsWith('Fellow Member sent you a direct message: "'));
    expect(shade.split('"')[1], 'A' * 80);
  });

  test('feature vote keeps one row per feature for a member', () async {
    final api = handlers();
    final first = await api.handle(
      method: 'POST',
      path: '/api/v1/feature-votes',
      body: {'featureId': 'quiet-hours', 'memberId': 'member-a', 'userVoted': true},
    );
    expect(first.body['votes'], 1);
    final second = await api.handle(
      method: 'POST',
      path: '/api/v1/feature-votes',
      body: {'featureId': 'quiet-hours', 'memberId': 'member-a', 'userVoted': false},
    );
    expect(second.body['votes'], 0);
  });

  test('feedback stores the note and can record a filed issue', () async {
    final api = handlers(
      issueFiler: (note) async => (number: 7, htmlUrl: 'https://example.com/issues/7'),
    );
    final result = await api.handle(
      method: 'POST',
      path: '/api/v1/feedback',
      body: {'sentiment': 'confused', 'message': 'The label is unclear', 'memberId': 'member-a'},
    );
    expect(result.body['stored'], isTrue);
    expect(result.body['forwarded'], isTrue);
    expect(result.body['githubIssueNumber'], 7);
    expect(result.body.containsKey('email'), isFalse);
  });

  test('session audit start and end use the token and drop an email row', () async {
    final api = handlers();
    final started = await api.handle(
      method: 'POST',
      path: '/api/v1/session-audit',
      body: {
        'action': 'start',
        'row': {
          'timezone': 'UTC',
          'osName': 'android',
          'appVersion': '0.9.9',
          'platform': 'android',
          'sessionStartedAt': '2026-12-06T18:00:00.000Z',
        },
      },
    );
    expect(started.status, 200);
    final rowId = started.body['rowId'] as String;
    final token = started.body['endToken'] as String;
    final ended = await api.handle(
      method: 'POST',
      path: '/api/v1/session-audit',
      body: {
        'action': 'end',
        'rowId': rowId,
        'endToken': token,
        'sessionEndedAt': '2026-12-06T18:05:00.000Z',
      },
    );
    expect(ended.status, 200);
    final rejected = await api.handle(
      method: 'POST',
      path: '/api/v1/session-audit',
      body: {
        'action': 'start',
        'row': {
          'timezone': 'UTC',
          'osName': 'android',
          'appVersion': '0.9.9',
          'platform': 'android',
          'sessionStartedAt': '2026-12-06T18:00:00.000Z',
          'city': 'tester@example.com',
        },
      },
    );
    expect(rejected.status, 400);
  });

  test('backup writes require a token and round-trip a row', () async {
    final api = handlers(backupToken: 'backup-token');
    final refused = await api.handle(
      method: 'PUT',
      path: '/api/v1/backup/rows',
      body: {
        'tableId': 'backup_users',
        'rowId': 'member-a',
        'data': {'sourcePath': 'users/member-a'},
      },
    );
    expect(refused.status, 401);
    final stored = await api.handle(
      method: 'PUT',
      path: '/api/v1/backup/rows',
      headers: {'X-Belong-Preprod-Token': 'backup-token'},
      body: {
        'tableId': 'backup_users',
        'rowId': 'member-a',
        'data': {'sourcePath': 'users/member-a', 'payload': '{}'},
      },
    );
    expect(stored.status, 200);
    final listed = await api.handle(
      method: 'GET',
      path: '/api/v1/backup/rows',
      headers: {'X-Belong-Preprod-Token': 'backup-token'},
      query: {'tableId': 'backup_users'},
    );
    final rows = listed.body['rows'] as List;
    expect(rows, hasLength(1));
  });

  test('account deletion omits email and blocks production flavor', () async {
    final api = handlers();
    final deleted = await api.handle(
      method: 'POST',
      path: '/api/v1/account-deletion',
      body: {
        'action': 'delete',
        'memberId': 'member-a',
        'flavor': 'dev',
        'email': 'member@example.com',
      },
    );
    expect(deleted.status, 200);
    final status = await api.handle(
      method: 'POST',
      path: '/api/v1/account-deletion',
      body: {'action': 'status', 'memberId': 'member-a', 'flavor': 'dev'},
    );
    expect(status.body['softDeleted'], isTrue);
    final prod = await api.handle(
      method: 'POST',
      path: '/api/v1/account-deletion',
      body: {'action': 'delete', 'memberId': 'member-a', 'flavor': 'prod'},
    );
    expect(prod.status, 400);
    final store = api.store as MemoryBelongStore;
    expect(store.deletions.values.single.memberId, 'member-a');
  });

  test('quiet fcm payload uses the calm channel', () {
    final payload = fcmMessage(
      token: 'device-token-1',
      body: 'Fellow Member sent you a direct message',
      quiet: true,
      schedule: 'immediateGentle',
    );
    final message = payload['message'] as Map;
    final android = message['android'] as Map;
    expect(android['priority'], 'NORMAL');
    expect((android['notification'] as Map)['channel_id'], 'calm_digest_channel_v2');
    final data = message['data'] as Map;
    expect(data['type'], 'direct_message');
    expect(data['category'], 'direct_message');
    expect(data['quiet'], 'true');
  });

  test('an older vote revision does not restore a removed vote', () async {
    final api = handlers();
    await api.handle(
      method: 'POST',
      path: '/api/v1/feature-votes',
      body: {'featureId': 'quiet-hours', 'memberId': 'member-a', 'userVoted': false, 'revision': 2},
    );
    final older = await api.handle(
      method: 'POST',
      path: '/api/v1/feature-votes',
      body: {'featureId': 'quiet-hours', 'memberId': 'member-a', 'userVoted': true, 'revision': 1},
    );
    expect(older.body['votes'], 0);
    expect(older.body['revision'], 2);
  });

  test('a verified member cannot read another mailbox', () async {
    final api = BelongHandlers(
      store: MemoryBelongStore(),
      memberVerifier: (token) async => token == 'good-token' ? 'member-a' : null,
      clock: _clock,
    );
    await api.handle(
      method: 'POST',
      path: '/api/v1/dm-mirror',
      body: {'idToken': 'good-token', ...messageBody()},
    );
    final refused = await api.handle(
      method: 'GET',
      path: '/api/v1/mailbox',
      headers: {'Authorization': 'Bearer good-token'},
      query: {'participantId': 'member-b'},
    );
    expect(refused.status, 403);
  });

  test('the production web origin gets no access-control header', () {
    expect(accessControlAllowOrigin('https://belongonthespectrum.web.app'), isNull);
    expect(
      accessControlAllowOrigin('https://dev-belongonthespectrum.web.app'),
      'https://dev-belongonthespectrum.web.app',
    );
    expect(
      accessControlAllowOrigin('https://qa-belongonthespectrum.web.app'),
      'https://qa-belongonthespectrum.web.app',
    );
    expect(accessControlAllowOrigin('http://127.0.0.1:8082'), 'http://127.0.0.1:8082');
  });

  test('a private proxy uses the forwarded client and a public peer does not', () {
    expect(
      sessionCallerKey(directAddress: '172.18.0.3', forwardedFor: '203.0.113.8, 172.18.0.3'),
      '203.0.113.8',
    );
    expect(
      sessionCallerKey(directAddress: '203.0.113.9', forwardedFor: '198.51.100.4'),
      '203.0.113.9',
    );
  });
}
