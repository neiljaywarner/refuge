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
    expect(
      bemaKeepsFeedPost(weeklyDiscussionPost(currentBemaWeeklyStudy)),
      isTrue,
    );
  });

  test('current study stays findable even if the registry list is stale', () {
    expect(
      weeklyStudyForPostId(currentBemaWeeklyStudy.discussionPostId)
          ?.episodeNumber,
      currentBemaWeeklyStudy.episodeNumber,
    );
    expect(
      bemaWeeklyStudyRegistry().map((study) => study.episodeNumber),
      contains(currentBemaWeeklyStudy.episodeNumber),
    );
  });

  test('ordinary prayers and identity words stay visible', () {
    final prayer = Post(
      id: 'prayer-refuge-1',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: '[Prayer Request]',
      content: 'God is our refuge and strength.',
      timestamp: DateTime.utc(2026, 11, 29),
      reactions: const {},
    );
    final identity = Post(
      id: 'prayer-identity-1',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: '[Fellowship]',
      content: 'I am autistic and grateful for this group.',
      timestamp: DateTime.utc(2026, 11, 29),
      reactions: const {},
    );
    final foreignBrand = Post(
      id: 'prayer-brand-1',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: '[General Chat]',
      content: 'Hello from Belong on the Spectrum.',
      timestamp: DateTime.utc(2026, 11, 29),
      reactions: const {},
    );
    expect(bemaKeepsFeedPost(prayer), isTrue);
    expect(bemaKeepsFeedPost(identity), isTrue);
    expect(bemaKeepsFeedPost(foreignBrand), isFalse);
  });

  test('a member named Weekly Study keeps their own post text', () {
    const memberWords = 'I chose this display name; this is my reflection.';
    final memberWeeklyName = Post(
      id: 'study-weekly-display-name',
      authorName: 'Weekly Study',
      spaceKey: 'study',
      toneTag: '[Relatable]',
      content: memberWords,
      timestamp: DateTime.utc(2026, 11, 29),
      reactions: const {},
    );
    expect(weeklyStudyForPost(memberWeeklyName), isNull);
    expect(bemaKeepsFeedPost(memberWeeklyName), isTrue);
  });

  test('a member named Weekly Study keeps text that mentions an episode inline', () {
    const memberWords = 'BEMA 184 was good; these are my own thoughts.';
    final memberWeeklyName = Post(
      id: 'study-weekly-episode-mention',
      authorName: 'Weekly Study',
      spaceKey: 'study',
      toneTag: '[Relatable]',
      content: memberWords,
      timestamp: DateTime.utc(2026, 11, 29),
      reactions: const {},
    );
    expect(weeklyStudyForPost(memberWeeklyName), isNull);
    expect(bemaKeepsFeedPost(memberWeeklyName), isTrue);
  });

  test('member reflections about an earlier episode stay in the feed', () {
    final memberNote = Post(
      id: 'study-member-183',
      authorName: 'Fellow Member',
      spaceKey: 'study',
      toneTag: '[Bible Deep-Dive]',
      content:
          'BEMA 183, Revelation — Seals from Scripture is still on my mind.',
      timestamp: DateTime.utc(2026, 11, 29),
      reactions: const {},
    );
    final staleAuto = Post(
      id: 'generated-stale-183',
      authorName: 'Weekly Study',
      spaceKey: 'study',
      toneTag: '[Resource]',
      content: 'BEMA 183, Revelation — Seals from Scripture',
      timestamp: DateTime.utc(2026, 11, 29),
      reactions: const {},
    );
    expect(weeklyStudyForPost(memberNote), isNull);
    expect(bemaKeepsFeedPost(memberNote), isTrue);
    expect(weeklyStudyForPost(staleAuto)?.episodeNumber, 183);
    expect(bemaKeepsFeedPost(staleAuto), isFalse);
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
