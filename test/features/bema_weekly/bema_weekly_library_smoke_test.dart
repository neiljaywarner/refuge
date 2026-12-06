import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/bema_weekly/bema_this_week_card.dart';
import 'package:refuge4serverpod/src/features/bema_weekly/bema_weekly_study.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/post.dart';

void main() {
  test('episode 184 is the current study and older Belong rows stay out of the bema feed rule', () {
    expect(currentBemaWeeklyStudy.episodeNumber, 184);
    expect(currentBemaWeeklyStudy.title, 'Revelation — Let the Games Begin');
    expect(weeklyDiscussionPost(currentBemaWeeklyStudy).id, 'bema-week-184');

    final olderBelongRow = Post(
      id: 'belong-prayer-1',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: '[Prayer Request]',
      content: 'Holding the fellowship in prayer.',
      timestamp: DateTime.utc(2026, 11, 1),
      reactions: const {},
    );
    expect(bemaKeepsFeedPost(olderBelongRow), isFalse);
    expect(bemaKeepsFeedPost(weeklyDiscussionPost(currentBemaWeeklyStudy)), isTrue);
  });

  testWidgets('the This Week card names episode 184', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BemaThisWeekCard(
            study: currentBemaWeeklyStudy,
            primaryColor: const Color(0xFF2EA4F9),
            isContrast: false,
            onJoinCall: () {},
            onOpenDiscussion: () {},
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('bema_this_week_card')), findsOneWidget);
    expect(find.text('THIS WEEK · BEMA 184'), findsOneWidget);
    expect(find.text('Revelation — Let the Games Begin'), findsOneWidget);
    expect(find.text('Join the weekly call'), findsOneWidget);
  });
}
