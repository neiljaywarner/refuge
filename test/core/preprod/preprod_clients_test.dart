import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/core/preprod/belong_preprod_config.dart';
import 'package:refuge4serverpod/src/core/preprod/preprod_clients.dart';
import 'package:refuge4serverpod/src/features/account_deletion/domain/account_deletion_record.dart';
import 'package:refuge4serverpod/src/features/messages/data/direct_message_mirror.dart';
import 'package:refuge4serverpod/src/features/messages/domain/stored_direct_message.dart';

void main() {
  const inactive = BelongPreprodConfig(
    enabled: false,
    apiUrl: 'https://belong-preprod.refugesite.com',
    apiToken: '',
    flavorSlug: 'dev',
  );
  const active = BelongPreprodConfig(
    enabled: true,
    apiUrl: 'https://belong-preprod.refugesite.com',
    apiToken: 'preprod-token',
    flavorSlug: 'dev',
  );

  test('an inactive build keeps the Appwrite mirror', () {
    expect(selectDirectMessageMirror(config: inactive), isA<AppwriteFunctionDirectMessageMirror>());
  });

  test('an active build posts the message fields and the header', () async {
    Uri? seen;
    Map<String, String>? headers;
    String? raw;
    final mirror = PreprodDirectMessageMirror(
      config: active,
      post: (uri, sentHeaders, jsonBody) async {
        seen = uri;
        headers = sentHeaders;
        raw = jsonBody;
        return (status: 200, body: '{"mirrored":true}');
      },
    );
    await mirror.copyMessage(
      StoredDirectMessage(
        id: 'dm-1',
        threadId: 'thread-1',
        senderId: 'member-a',
        senderName: 'Fellow Member',
        recipientIds: const ['member-b'],
        recipientNames: const ['Sarah K.'],
        participantIds: const ['member-a', 'member-b'],
        content: 'Hello',
        sentAt: DateTime.utc(2026, 12, 6, 18),
      ),
    );
    expect(seen.toString(), 'https://belong-preprod.refugesite.com/api/v1/dm-mirror');
    expect(headers?['X-Belong-Preprod-Token'], 'preprod-token');
    final decoded = jsonDecode(raw!) as Map<String, dynamic>;
    expect((decoded['message'] as Map)['id'], 'dm-1');
    expect((decoded['message'] as Map)['content'], 'Hello');
  });

  test('a deletion post does not send the email address', () async {
    String? raw;
    final sink = PreprodAccountDeletionSink(
      config: active,
      post: (uri, headers, jsonBody) async {
        raw = jsonBody;
        return (status: 200, body: '{"ok":true,"softDeleted":true}');
      },
    );
    await sink.softDelete(
      AccountDeletionRecord(
        userId: 'member-a',
        displayName: 'Fellow Member',
        email: 'tester@example.com',
        flavor: 'dev',
        deletedAt: DateTime.utc(2026, 12, 6, 18),
      ),
    );
    expect(raw, isNot(contains('tester@example.com')));
    expect(raw, contains('member-a'));
    expect(await sink.isSoftDeleted(userId: 'member-a', flavor: 'dev'), isTrue);
  });
}
