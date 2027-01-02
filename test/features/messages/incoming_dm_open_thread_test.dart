import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge4serverpod/src/features/messages/data/direct_message_mailbox.dart';
import 'package:refuge4serverpod/src/features/messages/data/direct_message_providers.dart';
import 'package:refuge4serverpod/src/features/messages/domain/message_recipient.dart';
import 'package:refuge4serverpod/src/features/messages/domain/stored_direct_message.dart';
import 'package:refuge4serverpod/src/features/messages/presentation/refuge_messages_view.dart';

/// Steps for `incoming_dm_open_thread.feature` (#1361).
///
/// The in-memory mailbox stands in for the shared message store. The other
/// member's send is a new stored message, the same change a live snapshot
/// delivers to the recipient.
const _viewer = 'member-b';
const _other = 'member-a';
final _threadId = StoredDirectMessage.computeThreadId([_viewer, _other]);

StoredDirectMessage _stored({
  required String id,
  required String senderId,
  required String senderName,
  required String content,
  required DateTime sentAt,
}) => StoredDirectMessage(
  id: id,
  threadId: _threadId,
  senderId: senderId,
  senderName: senderName,
  recipientIds: [senderId == _viewer ? _other : _viewer],
  recipientNames: [senderId == _viewer ? 'Member A' : 'Member B'],
  participantIds: [_viewer, _other],
  content: content,
  sentAt: sentAt,
);

class _OpenThread {
  _OpenThread(this.mailbox);

  final InMemoryDirectMessageMailbox mailbox;
  var _incoming = 0;

  void receiveFromOther(String content) {
    _incoming++;
    mailbox.cacheMessage(
      _stored(
        id: 'incoming-$_incoming',
        senderId: _other,
        senderName: 'Member A',
        content: content,
        sentAt: DateTime.now().add(Duration(seconds: _incoming)),
      ),
    );
  }
}

Future<_OpenThread> _givenOpenThread(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(430, 1200);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final mailbox = InMemoryDirectMessageMailbox();
  mailbox.cacheMessage(
    _stored(
      id: 'first-message',
      senderId: _other,
      senderName: 'Member A',
      content: 'Hello from the study group.',
      sentAt: DateTime(2026, 12, 30, 9),
    ),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        directMessageMailboxOverrideProvider.overrideWithValue(mailbox),
        directMessageViewerIdProvider.overrideWithValue(_viewer),
        messageRecipientIncludeSamplesProvider.overrideWithValue(false),
      ],
      child: const MaterialApp(home: RefugeMessagesView()),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key('thread-$_threadId')));
  await tester.pumpAndSettle();
  expect(find.text('Hello from the study group.'), findsOneWidget);
  expect(find.byKey(const Key('reply-message-field')), findsOneWidget);
  return _OpenThread(mailbox);
}

void main() {
  testWidgets(
    'Scenario: A message sent while the recipient has the thread open appears without a reload',
    (tester) async {
      final thread = await _givenOpenThread(tester);

      thread.receiveFromOther('See you at the quiet table.');
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('reply-message-field')), findsOneWidget);
      expect(find.text('See you at the quiet table.'), findsOneWidget);
    },
  );

  testWidgets('Scenario: A second incoming message also appears in the open thread', (
    tester,
  ) async {
    final thread = await _givenOpenThread(tester);

    thread.receiveFromOther('See you at the quiet table.');
    await tester.pumpAndSettle();
    thread.receiveFromOther('I saved you a seat.');
    await tester.pumpAndSettle();

    expect(find.text('I saved you a seat.'), findsOneWidget);
    expect(find.text('See you at the quiet table.'), findsOneWidget);
  });

  testWidgets(
    'Scenario: A reply sent from the open thread is not shown twice when the thread updates',
    (tester) async {
      final thread = await _givenOpenThread(tester);

      await tester.enterText(
        find.byKey(const Key('reply-message-field')),
        'Thank you, see you there.',
      );
      await tester.tap(find.byKey(const Key('send-reply-button')));
      await tester.pumpAndSettle();
      // The store echoes the reply under its own stored id.
      thread.mailbox.cacheMessage(
        _stored(
          id: 'stored-own-reply',
          senderId: _viewer,
          senderName: 'Member B',
          content: 'Thank you, see you there.',
          sentAt: DateTime.now().add(const Duration(seconds: 1)),
        ),
      );
      await tester.pumpAndSettle();
      thread.receiveFromOther('See you at the quiet table.');
      await tester.pumpAndSettle();

      expect(find.text('Thank you, see you there.'), findsOneWidget);
      expect(find.text('See you at the quiet table.'), findsOneWidget);
    },
  );

  for (final nextViewer in <String?>[null, 'member-c']) {
    final scenario = nextViewer == null
        ? 'Signing out clears the private thread that was open'
        : "Switching accounts shows only the new account's conversations";
    testWidgets('Scenario: $scenario', (tester) async {
      final mailbox = InMemoryDirectMessageMailbox();
      mailbox.cacheMessage(
        _stored(
          id: 'first-message',
          senderId: _other,
          senderName: 'Member A',
          content: 'Hello from the study group.',
          sentAt: DateTime(2026, 12, 30, 9),
        ),
      );
      final viewer = StateProvider<String?>((ref) => _viewer);
      final container = ProviderContainer(
        overrides: [
          directMessageMailboxOverrideProvider.overrideWithValue(mailbox),
          directMessageViewerIdProvider.overrideWith((ref) => ref.watch(viewer)),
          messageRecipientIncludeSamplesProvider.overrideWithValue(true),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: RefugeMessagesView()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('thread-$_threadId')));
      await tester.pumpAndSettle();
      expect(find.text('Hello from the study group.'), findsOneWidget);

      container.read(viewer.notifier).state = nextViewer;
      await tester.pumpAndSettle();

      expect(find.text('Hello from the study group.'), findsNothing);
      expect(find.byKey(const Key('reply-message-field')), findsNothing);
    });
  }
}
