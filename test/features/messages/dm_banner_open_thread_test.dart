import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge4serverpod/src/features/messages/domain/message_thread.dart';
import 'package:refuge4serverpod/src/features/messages/domain/stored_direct_message.dart';
import 'package:refuge4serverpod/src/features/messages/presentation/direct_message_arrival_banner.dart';
import 'package:refuge4serverpod/src/features/messages/presentation/refuge_messages_view.dart';

/// Steps for `dm_banner_open_thread.feature` (#1362).
const _viewer = 'member-b';
const _other = 'member-a';
final _threadId = StoredDirectMessage.computeThreadId([_viewer, _other]);

final _threads = [
  MessageThread(
    id: _threadId,
    participantName: 'Member A',
    avatarInitials: 'MA',
    previewSnippet: 'Hello from the study group.',
    lastActivity: DateTime(2026, 12, 30, 9),
    participantIds: const [_viewer, _other],
    recipientIds: const [_other],
    messages: [
      DirectMessage(
        id: 'first-message',
        senderName: 'Member A',
        isFromMe: false,
        content: 'Hello from the study group.',
        sentAt: DateTime(2026, 12, 30, 9),
      ),
    ],
  ),
];

late ProviderContainer _container;

Future<void> _pumpMessages(WidgetTester tester, {String? openThreadId}) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: _container,
      child: MaterialApp(
        home: RefugeMessagesView(initialThreads: _threads, initialActiveThreadId: openThreadId),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _givenMessagesList(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(430, 1200);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  _container = ProviderContainer();
  addTearDown(_container.dispose);
  await _pumpMessages(tester);
}

void main() {
  test('Scenario: A new message in the thread on screen does not show a banner', () {
    expect(
      isDirectMessageForOpenThread(messageThreadId: _threadId, openThreadId: _threadId),
      isTrue,
    );
  });

  test('Scenario: A new message in another thread still shows a banner', () {
    expect(
      isDirectMessageForOpenThread(messageThreadId: 'member-b_member-c', openThreadId: _threadId),
      isFalse,
    );
    expect(isDirectMessageForOpenThread(messageThreadId: _threadId, openThreadId: null), isFalse);
    expect(isDirectMessageForOpenThread(messageThreadId: null, openThreadId: null), isFalse);
  });

  testWidgets('Scenario: Opening a thread marks it as on screen, and going back clears it', (
    tester,
  ) async {
    await _givenMessagesList(tester);
    expect(_container.read(openDirectMessageThreadIdProvider), isNull);

    await tester.tap(find.byKey(Key('thread-$_threadId')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reply-message-field')), findsOneWidget);
    expect(_container.read(openDirectMessageThreadIdProvider), _threadId);

    await tester.tap(find.byKey(const Key('back-to-messages-list')));
    await tester.pumpAndSettle();
    expect(_container.read(openDirectMessageThreadIdProvider), isNull);

    // Leaving the Messages tab disposes the view while a thread is open.
    await tester.tap(find.byKey(Key('thread-$_threadId')));
    await tester.pumpAndSettle();
    expect(_container.read(openDirectMessageThreadIdProvider), _threadId);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: _container,
        child: const MaterialApp(home: SizedBox()),
      ),
    );
    await tester.pumpAndSettle();
    expect(_container.read(openDirectMessageThreadIdProvider), isNull);
  });
}
