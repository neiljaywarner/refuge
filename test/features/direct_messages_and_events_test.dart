import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:patrol_finders/patrol_finders.dart';
import 'package:refuge4serverpod/main.dart';
import 'package:refuge4serverpod/src/features/events/domain/sensory_event.dart';
import 'package:refuge4serverpod/src/features/events/presentation/actually_autistic_events_view.dart';
import 'package:refuge4serverpod/src/features/messages/domain/message_thread.dart';
import 'package:refuge4serverpod/src/features/messages/presentation/refuge_messages_view.dart';
import 'package:refuge4serverpod/src/features/messages/presentation/calm_notifications_view.dart';

void main() {
  group('Pragmatic Unit TDD: DirectMessage & MessageThread', () {
    test('sampleThreads provides welcoming initial community threads', () {
      final threads = MessageThread.sampleThreads();
      expect(threads.length, 3);
      expect(threads.first.participantName, 'Marty & Community Team');
      expect(threads.first.unreadCount, 0);
      expect(threads.first.messages.isNotEmpty, isTrue);
    });

    test('MessageThread copyWith preserves unmodified fields and updates new ones', () {
      final thread = MessageThread.sampleThreads().first;
      final updated = thread.copyWith(unreadCount: 0, previewSnippet: 'Updated preview');
      expect(updated.unreadCount, 0);
      expect(updated.previewSnippet, 'Updated preview');
      expect(updated.id, thread.id);
      expect(updated.participantName, thread.participantName);
    });
  });

  group('Pragmatic Unit TDD: SensoryEvent', () {
    test('sampleEvents provides detailed sensory indicators', () {
      final events = SensoryEvent.sampleEvents();
      expect(events.length, 3);
      final boardGames = events.firstWhere((e) => e.id == 'event-board-games');
      expect(boardGames.quietRoomAvailable, isTrue);
      expect(boardGames.lightingLevel, contains('Soft warm lamps'));
      expect(boardGames.soundLevel, contains('Low ambient'));
      expect(boardGames.userRsvpd, isFalse);
    });

    test('SensoryEvent copyWith updates RSVP and count cleanly', () {
      final event = SensoryEvent.sampleEvents().first;
      final rsvpd = event.copyWith(userRsvpd: true, rsvpCount: event.rsvpCount + 1);
      expect(rsvpd.userRsvpd, isTrue);
      expect(rsvpd.rsvpCount, event.rsvpCount + 1);
    });
  });

  patrolWidgetTest(
    'BDD (patrol_finders): Direct Messages thread list, calm digest toggle, and sending a reply',
    ($) async {
      await $.pumpWidgetAndSettle(
        const ProviderScope(
          child: MaterialApp(home: Scaffold(body: RefugeMessagesView())),
        ),
      );

      // 1. Verify thread list & Calm Batched Digest toggle
      expect($('Direct Messages'), findsOneWidget);
      expect($('Calm Batched Digest is Active (quiet daily summary)'), findsOneWidget);
      expect($(Switch), findsOneWidget);

      // 2. Toggle Calm Batched Digest
      await $(Switch).tap();
      expect($('Calm Batched Digest is Disabled (realtime alerts)'), findsOneWidget);

      // 3. Tap on a conversation thread
      await $(const Key('thread-thread-welcome')).tap();
      expect($('Marty & Community Team'), findsOneWidget);
      expect($(find.textContaining('Welcome to Belong!')), findsWidgets);

      // 4. Send a reply
      await $(const Key('reply-message-field'))
          .enterText('Hello Marty, thank you for welcoming me!');
      await $(const Key('send-reply-button')).tap();
      expect($('Hello Marty, thank you for welcoming me!'), findsOneWidget);

      // 5. Navigate back to thread list
      await $(const Key('back-to-messages-list')).tap();
      expect($('Direct Messages'), findsOneWidget);
    },
  );

  patrolWidgetTest(
    'BDD (patrol_finders): Calm Notifications view delivers unhurried updates without stress',
    ($) async {
      await $.pumpWidgetAndSettle(
        const ProviderScope(child: MaterialApp(home: CalmNotificationsView())),
      );

      expect($('Notifications'), findsOneWidget);
      expect($('Inbox'), findsOneWidget);
      expect($('Mentions'), findsOneWidget);
      expect($('Threads'), findsOneWidget);
      expect($('Following'), findsOneWidget);
    },
  );

  patrolWidgetTest(
    'BDD (patrol_finders): Actually Autistic Events shows Coming Soon placeholder (#689, #1269)',
    ($) async {
      await $.pumpWidgetAndSettle(RefugeApp(repository: LocalPostRepository()));
      await $(const Key('subnav_spaces_tab')).tap();
      await $.pumpAndSettle();

      final item = find.byKey(const Key('space_tile_actually_autistic_events'));
      await $.tester.scrollUntilVisible(
        item,
        300,
        scrollable: find.descendant(
          of: find.byKey(const Key('belong_spaces_directory_list')),
          matching: find.byType(Scrollable),
        ),
      );
      await $.pumpAndSettle();
      await $.tester.ensureVisible(item);
      await $.tester.tap(item);
      await $.pumpAndSettle();

      expect(find.byType(ComingSoonView), findsOneWidget);
      final placeholder = $.tester.widget<ComingSoonView>(find.byType(ComingSoonView));
      expect(placeholder.title, 'Actually Autistic Events');
      expect(placeholder.emoji, '🗓️');
      expect(placeholder.description, 'Upcoming sensory-friendly meetups & gatherings');
      expect(placeholder.trackedIssueNumber, 28);
      expect($('Coming Soon'), findsOneWidget);
      expect($('This space is still being prepared.'), findsOneWidget);
      expect(find.textContaining('Issue #'), findsNothing);
      expect($('Actually Autistic Weekly Online Fellowship'), findsNothing);
      expect($('Sensory-Friendly Board Game Night'), findsNothing);
      expect($('RSVP'), findsNothing);
      expect($(const Key('rsvp-button-event-weekly-online')), findsNothing);
      expect(find.byType(ActuallyAutisticEventsView), findsNothing);

      final card = find.descendant(of: find.byType(ComingSoonView), matching: find.byType(Card));
      expect(card, findsOneWidget);
      expect($.tester.widget<Card>(card).elevation, 0);

      await $(const Key('coming_soon_back_to_spaces')).tap();
      await $.pumpAndSettle();
      expect(find.byType(ComingSoonView), findsNothing);
      expect($(const Key('belong_spaces_directory_list')), findsOneWidget);
    },
  );

  patrolWidgetTest('BDD (patrol_finders): Full App navigation switches into Msgs tab smoothly', (
    $,
  ) async {
    await $.pumpWidgetAndSettle(RefugeApp(repository: LocalPostRepository()));

    // Tap bottom tab Msgs via unselected icon
    await $(Icons.chat_bubble_outline_rounded).tap();
    expect($('Direct Messages'), findsOneWidget);
    expect($('Calm Batched Digest is Active (quiet daily summary)'), findsOneWidget);
  });
}
