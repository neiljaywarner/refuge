import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:patrol/patrol.dart';
import 'package:refuge4serverpod/src/features/messages/data/direct_message_mailbox.dart';
import 'package:refuge4serverpod/src/features/messages/data/direct_message_providers.dart';
import 'package:refuge4serverpod/src/features/messages/domain/stored_direct_message.dart';
import 'package:refuge4serverpod/src/features/messages/presentation/refuge_messages_view.dart';

/// Patrol flow for the incoming direct message scenarios (#1361).
///
/// Uses an in-memory mailbox so the flow needs no second device or account.
void main() {
  patrolTest('incoming direct message appears in the open thread without reload', ($) async {
    const viewer = 'member-b';
    const other = 'member-a';
    final threadId = StoredDirectMessage.computeThreadId([viewer, other]);

    StoredDirectMessage message(String id, String content, DateTime sentAt) => StoredDirectMessage(
      id: id,
      threadId: threadId,
      senderId: other,
      senderName: 'Member A',
      recipientIds: const [viewer],
      recipientNames: const ['Member B'],
      participantIds: const [viewer, other],
      content: content,
      sentAt: sentAt,
    );

    final mailbox = InMemoryDirectMessageMailbox();
    mailbox.cacheMessage(
      message('first-message', 'Hello from the study group.', DateTime(2026, 12, 30, 9)),
    );
    await $.pumpWidgetAndSettle(
      ProviderScope(
        overrides: [
          directMessageMailboxOverrideProvider.overrideWithValue(mailbox),
          directMessageViewerIdProvider.overrideWithValue(viewer),
          messageRecipientIncludeSamplesProvider.overrideWithValue(false),
        ],
        child: const MaterialApp(home: RefugeMessagesView()),
      ),
    );

    await $(Key('thread-$threadId')).tap();
    await $.pumpAndSettle();
    expect(find.text('Hello from the study group.'), findsOneWidget);

    mailbox.cacheMessage(
      message('incoming-message', 'See you at the quiet table.', DateTime.now()),
    );
    await $.pumpAndSettle();

    expect(find.byKey(const Key('reply-message-field')), findsOneWidget);
    expect(find.text('See you at the quiet table.'), findsOneWidget);

    await $(const Key('back-to-messages-list')).tap();
    await $.pumpAndSettle();
    expect(find.byKey(Key('thread-$threadId')), findsOneWidget);
    expect(find.text('See you at the quiet table.'), findsOneWidget);
  });
}
