import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_messages_ui/refuge_messages_ui.dart';

const _body = 'Glad you are here. No need to reply until you are ready.';

/// Calendar day far enough back that the label stays "Oct 20".
final _oct20 = DateTime(2020, 10, 20, 15, 30);

RefugeMessageThread _thread() => RefugeMessageThread(
  id: 'dm-1',
  participantName: 'Fellow Member',
  avatarInitials: 'FM',
  previewSnippet: _body,
  lastActivity: DateTime.now(),
  unreadCount: 2,
  messages: [
    RefugeDirectMessage(
      id: 'm-1',
      senderName: 'Fellow Member',
      isFromMe: false,
      content: _body,
      sentAt: _oct20,
    ),
  ],
);

/// Stands in for the network: records what the inbox asks it to send.
class _FakeTransport {
  final replies = <(RefugeMessageThread, String)>[];

  Future<void> send(RefugeMessageThread before, String text) async => replies.add((before, text));
}

class _Host extends HookWidget {
  const _Host(this.transport);

  final _FakeTransport transport;

  @override
  Widget build(BuildContext context) {
    final threads = useState([_thread()]);
    final active = useState<RefugeMessageThread?>(null);
    return RefugeMessagesInbox<RefugeMessageThread>(
      threads: threads,
      activeThread: active,
      onNewMessage: () {},
      onReplySent: transport.send,
    );
  }
}

Future<void> _pumpInbox(WidgetTester tester, [_FakeTransport? transport]) => tester.pumpWidget(
  MaterialApp(
    scaffoldMessengerKey: RefugeMessageArrivalBanner.messengerKey,
    home: _Host(transport ?? _FakeTransport()),
  ),
);

Future<void> _openCompose(WidgetTester tester, RefugeMessageSendOutcome outcome) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: RefugeNewMessageSheet(
          directory: [
            RefugeMessageRecipient(
              id: 'uid-1',
              name: 'Sarah K.',
              initials: 'SK',
              subtitle: 'Community member',
              matches: (query) => 'sarah k.'.contains(query.toLowerCase()),
            ),
          ],
          onSendMessage: (_, _, _, _) async => outcome,
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const Key('member_picker_item_Sarah K.')));
  await tester.enterText(find.byKey(const Key('new_message_content_input')), 'Hello');
  await tester.ensureVisible(find.byKey(const Key('send_new_message_button')));
  await tester.tap(find.byKey(const Key('send_new_message_button')));
  await tester.pump();
}

void main() {
  group('unit', () {
    test('relative labels move from minutes to a calendar day', () {
      final now = DateTime(2020, 10, 28, 12);
      String label(Duration ago) => refugeRelativeDate(now.subtract(ago), now);

      expect(label(const Duration(seconds: 5)), 'Just now');
      expect(label(const Duration(minutes: 15)), '15m ago');
      expect(label(const Duration(hours: 1)), '1 hr ago');
      expect(label(const Duration(days: 3)), '3 days ago');
      expect(refugeRelativeDate(_oct20, now), 'Oct 20');
    });

    test('a named thread is a group and shows its group name', () {
      final direct = _thread();
      final group = direct.copyWith(groupName: ' Friday Circle ');

      expect(direct.isGroup, isFalse);
      expect(direct.displayTitle, 'Fellow Member');
      expect(group.isGroup, isTrue);
      expect(group.displayTitle, 'Friday Circle');
    });
  });

  group('sociable', () {
    testWidgets('a direct message sent on 20 Oct shows Oct 20 beside the message', (tester) async {
      await _pumpInbox(tester);
      await tester.tap(find.byKey(const Key('thread-dm-1')));
      await tester.pumpAndSettle();

      expect(find.text(_body), findsOneWidget);
      expect(_body.contains('Oct 20'), isFalse);
      expect(
        tester.widget<Text>(find.byKey(const Key('direct_message_timestamp_m-1'))).data,
        'Oct 20',
      );
    });

    testWidgets('opening a thread clears unread and a reply reaches the transport', (tester) async {
      final transport = _FakeTransport();
      await _pumpInbox(tester, transport);
      expect(find.text('2'), findsOneWidget);

      await tester.tap(find.byKey(const Key('thread-dm-1')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('reply-message-field')), '  On my way  ');
      await tester.tap(find.byKey(const Key('send-reply-button')));
      await tester.pumpAndSettle();

      expect(find.text('On my way'), findsOneWidget);
      expect(transport.replies.single.$2, 'On my way');
      expect(transport.replies.single.$1.messages, hasLength(1));

      await tester.tap(find.byKey(const Key('back-to-messages-list')));
      await tester.pumpAndSettle();
      expect(find.text('2'), findsNothing);
      expect(find.text('On my way'), findsOneWidget);
    });

    testWidgets('search keeps matches and explains an empty result', (tester) async {
      await _pumpInbox(tester);
      await tester.enterText(find.byKey(const Key('search_messages_input')), 'nobody');
      await tester.pump();

      expect(find.text('No messages matching "nobody".'), findsOneWidget);
      await tester.tap(find.byKey(const Key('clear_search_messages_button')));
      await tester.pump();
      expect(find.byKey(const Key('thread-dm-1')), findsOneWidget);
    });

    testWidgets('an arriving message shows one quiet banner that can be dismissed', (tester) async {
      final feedback = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
        call,
      ) async {
        if (call.method.startsWith('SystemSound') || call.method.startsWith('HapticFeedback')) {
          feedback.add(call.method);
        }
        return null;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await _pumpInbox(tester);

      RefugeMessageArrivalBanner.show('  ');
      RefugeMessageArrivalBanner.show('David M. sent you a direct message');
      RefugeMessageArrivalBanner.show('David M. sent you a direct message');
      await tester.pumpAndSettle();

      expect(find.byType(MaterialBanner), findsOneWidget);
      expect(feedback, isEmpty);
      await tester.tap(find.text('Dismiss'));
      await tester.pumpAndSettle();
      expect(find.byType(MaterialBanner), findsNothing);
    });

    for (final (outcome, label) in [
      (RefugeMessageSendOutcome.delivered, 'OK, it worked'),
      (RefugeMessageSendOutcome.localOnly, 'Sent on this phone only.'),
      (RefugeMessageSendOutcome.deviceOnly, 'Not sent.'),
    ]) {
      testWidgets('compose reports ${outcome.name} as "$label"', (tester) async {
        await _openCompose(tester, outcome);

        expect(find.text(label), findsOneWidget);
        await tester.pump(const Duration(seconds: 2));
      });
    }

    testWidgets('a failed send keeps the draft and can be retried', (tester) async {
      var attempts = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => RefugeNewMessageSheet(
                    initialRecipients: [
                      RefugeMessageRecipient(
                        id: 'uid-1',
                        name: 'Sarah K.',
                        initials: 'SK',
                        subtitle: 'Community member',
                        matches: (_) => true,
                      ),
                    ],
                    onSendMessage: (_, _, content, _) async {
                      attempts++;
                      expect(content, 'Hello');
                      return attempts == 1
                          ? RefugeMessageSendOutcome.deviceOnly
                          : RefugeMessageSendOutcome.delivered;
                    },
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('new_message_content_input')), 'Hello');
      await tester.ensureVisible(find.byKey(const Key('send_new_message_button')));
      await tester.tap(find.byKey(const Key('send_new_message_button')));
      await tester.pump();

      expect(find.text('Not sent.'), findsOneWidget);
      expect(find.text('Hello'), findsOneWidget);
      await tester.tap(find.byKey(const Key('send_new_message_button')));
      await tester.pump();
      expect(attempts, 2);
      expect(find.text('OK, it worked'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.byType(RefugeNewMessageSheet), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('inbox and thread lay out at 2.0x text scale', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await _pumpInbox(tester);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byKey(const Key('thread-dm-1')));
      await tester.tap(find.byKey(const Key('thread-dm-1')));
      await tester.pumpAndSettle();
      expect(find.text(_body), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
