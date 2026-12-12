import 'dart:io';

import 'package:belong_preprod_server/belong_preprod.dart';
import 'package:belong_preprod_server/src/tenant.dart';
import 'package:test/test.dart';

void main() {
  test('config defines belong and bema and env can replace the bema project id', () {
    final catalog = TenantCatalog.loadDefault();
    expect(catalog.belong.slug, 'belong');
    expect(catalog.belong.firebaseProjectId, 'belongonthespectrum');
    expect(catalog.bySlug('bema')!.displayName, 'Bema');
    expect(catalog.bySlug('bema')!.firebaseProjectId, 'bema-preprod-placeholder');
    expect(catalog.belong.configured, isTrue);
    expect(catalog.bySlug('bema')!.configured, isFalse);
    expect(catalog.bySlug('bema')!.theme['primary'], '#3D5A80');
    expect(catalog.resolveHost(null)!.slug, 'belong');
    expect(catalog.resolveHost('belong-preprod.refugesite.com:443')!.slug, 'belong');
    expect(catalog.resolveHost('bema-preprod.refugesite.com')!.slug, 'bema');
    expect(catalog.resolveHost('unknown.example'), isNull);

    final overridden = TenantCatalog.parse(File('config/tenants.yaml').readAsStringSync(), {
      'TENANT_BEMA_FIREBASE_PROJECT_ID': 'bema-project-placeholder',
    });
    expect(overridden.bySlug('bema')!.firebaseProjectId, 'bema-project-placeholder');
    expect(overridden.bySlug('bema')!.configured, isFalse);
    expect(File('config/tenants.yaml').readAsStringSync(), isNot(contains('@')));
  });

  test('two tenants do not see each other and an unknown host is refused', () async {
    final api = _handlers(catalog: _configuredBema());

    final absent = await api.handle(method: 'GET', path: '/status');
    expect(absent.status, 200);
    expect(absent.body['tenant'], 'belong');
    expect(absent.body['displayName'], 'Belong');
    expect(absent.body['flavor'], 'belong');

    final bema = await api.handle(
      method: 'GET',
      path: '/status',
      headers: {'host': 'bema-preprod.refugesite.com'},
    );
    expect(bema.body['tenant'], 'bema');
    expect(bema.body['displayName'], 'Bema');

    final unknown = await api.handle(
      method: 'GET',
      path: '/status',
      headers: {'host': 'unknown.example'},
    );
    expect(unknown.status, 404);
    expect(unknown.body['error'], 'unknown tenant');

    for (final host in ['', 'bema-preprod.refugesite.com']) {
      final mirrored = await api.handle(
        method: 'POST',
        path: '/api/v1/dm-mirror',
        headers: {if (host.isNotEmpty) 'host': host},
        body: _message(host.isEmpty ? 'Belong note' : 'Bema note'),
      );
      expect(mirrored.status, 200, reason: host.isEmpty ? 'belong' : 'bema');
    }

    final belongBox = await api.handle(
      method: 'GET',
      path: '/api/v1/mailbox',
      query: {'participantId': 'member-a'},
    );
    final bemaBox = await api.handle(
      method: 'GET',
      path: '/api/v1/mailbox',
      headers: {'host': 'bema-preprod.refugesite.com'},
      query: {'participantId': 'member-a'},
    );
    expect(belongBox.body['tenant'], 'belong');
    expect(_contents(belongBox.body), ['Belong note']);
    expect(bemaBox.body['tenant'], 'bema');
    expect(_contents(bemaBox.body), ['Bema note']);

    await api.handle(
      method: 'POST',
      path: '/api/v1/feature-votes',
      body: {'featureId': 'calm-mode', 'memberId': 'member-a', 'userVoted': true},
    );
    await api.handle(
      method: 'POST',
      path: '/api/v1/feature-votes',
      headers: {'host': 'bema-preprod.refugesite.com'},
      body: {'featureId': 'calm-mode', 'memberId': 'member-b', 'userVoted': true},
    );
    final belongVotes = await api.handle(method: 'GET', path: '/api/v1/feature-votes');
    final bemaVotes = await api.handle(
      method: 'GET',
      path: '/api/v1/feature-votes',
      headers: {'host': 'BEMA-PREPROD.REFUGESITE.COM:443'},
    );
    expect(belongVotes.body['features'], [
      {
        'featureId': 'calm-mode',
        'votes': 1,
        'voterIds': ['member-a'],
      },
    ]);
    expect(bemaVotes.body['features'], [
      {
        'featureId': 'calm-mode',
        'votes': 1,
        'voterIds': ['member-b'],
      },
    ]);
  });

  test('an unconfigured tenant fails closed and status stays open', () async {
    final api = _handlers();
    expect(api.catalog.bySlug('bema')!.firebaseProjectId, 'bema-preprod-placeholder');
    expect(api.catalog.bySlug('bema')!.configured, isFalse);

    final bemaMailbox = await api.handle(
      method: 'GET',
      path: '/api/v1/mailbox',
      headers: {'host': 'bema-preprod.refugesite.com'},
      query: {'participantId': 'member-a'},
    );
    expect(bemaMailbox.status, 503);
    expect(bemaMailbox.body, {'error': 'tenant not configured'});

    final belongMailbox = await api.handle(
      method: 'GET',
      path: '/api/v1/mailbox',
      headers: {'host': 'belong-preprod.refugesite.com'},
      query: {'participantId': 'member-a'},
    );
    expect(belongMailbox.status, 200);
    expect(belongMailbox.body['tenant'], 'belong');
    expect(belongMailbox.body['messages'], isEmpty);

    final bemaStatus = await api.handle(
      method: 'GET',
      path: '/status',
      headers: {'host': 'bema-preprod.refugesite.com'},
    );
    expect(bemaStatus.status, 200);
    expect(bemaStatus.body['status'], 'ok');
    expect(bemaStatus.body['tenant'], 'bema');

    final belongStatus = await api.handle(method: 'GET', path: '/status');
    expect(belongStatus.status, 200);
    expect(belongStatus.body['tenant'], 'belong');
  });

  test('a module that is off for bema still works for belong', () async {
    final catalog = _configuredBema();
    final bema = catalog.bySlug('bema')!;
    final narrowed = catalog.replace(bema.copyWith(modules: {...bema.modules, 'backup': false}));
    final api = _handlers(catalog: narrowed, backupToken: 'backup-token');

    final blocked = await api.handle(
      method: 'GET',
      path: '/api/v1/backup/rows',
      headers: {'host': 'bema-preprod.refugesite.com', 'x-belong-preprod-token': 'backup-token'},
      query: {'tableId': 'backup_notes'},
    );
    expect(blocked.status, 404);
    expect(blocked.body['error'], 'module is off');

    final allowed = await api.handle(
      method: 'GET',
      path: '/api/v1/backup/rows',
      headers: {'x-belong-preprod-token': 'backup-token'},
      query: {'tableId': 'backup_notes'},
    );
    expect(allowed.status, 200);
    expect(allowed.body['rows'], isEmpty);
  });

  test('the member token is checked against that tenant firebase project', () async {
    String? seen;
    final api = _handlers(
      catalog: _configuredBema(),
      memberVerifier: (token) async {
        seen = BelongHandlers.activeTenant.firebaseProjectId;
        return token == 'token-placeholder-value' ? 'member-a' : null;
      },
    );
    final result = await api.handle(
      method: 'GET',
      path: '/api/v1/mailbox',
      headers: {
        'host': 'bema-preprod.refugesite.com',
        'authorization': 'Bearer token-placeholder-value',
      },
      query: {'participantId': 'member-a'},
    );
    expect(result.status, 200);
    expect(seen, 'bema-preprod');
  });
}

TenantCatalog _configuredBema() =>
    TenantCatalog.loadDefault(const {'TENANT_BEMA_FIREBASE_PROJECT_ID': 'bema-preprod'});

BelongHandlers _handlers({
  TenantCatalog? catalog,
  String backupToken = '',
  MemberTokenVerifier? memberVerifier,
}) {
  final shared = MemoryPartitions();
  final belong = MemoryBelongStore(partitions: shared);
  final bema = MemoryBelongStore(tenantId: 'bema', partitions: shared);
  return BelongHandlers(
    store: belong,
    stores: {'belong': belong, 'bema': bema},
    catalog: catalog,
    backupToken: backupToken,
    memberVerifier: memberVerifier,
    clock: () => DateTime.utc(2026, 12, 6, 18),
    idFactory: () => 'id-1',
  );
}

Map<String, Object?> _message(String content) => {
  'message': {
    'id': 'dm-shared',
    'threadId': 'thread-1',
    'senderId': 'member-a',
    'senderName': 'Fellow Member',
    'recipientIds': ['member-b'],
    'recipientNames': ['Community Member'],
    'participantIds': ['member-a', 'member-b'],
    'subject': '',
    'content': content,
    'sentAt': '2026-12-06T18:00:00.000Z',
  },
};

List<String> _contents(Map<String, Object?> body) {
  final messages = body['messages'];
  if (messages is! List) return const [];
  return [
    for (final message in messages)
      if (message is Map && message['content'] is String) message['content'] as String,
  ];
}
