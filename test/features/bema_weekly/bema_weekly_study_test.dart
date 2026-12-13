import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge4serverpod/src/features/branding/domain/community_brand_config.dart';
import 'package:refuge4serverpod/src/features/branding/presentation/brand_config_provider.dart';
import 'package:refuge4serverpod/src/features/bema_weekly/bema_this_week_card.dart';
import 'package:refuge4serverpod/src/features/bema_weekly/bema_weekly_study.dart';
import 'package:refuge4serverpod/src/features/profile/domain/member_profile.dart';
import 'package:refuge4serverpod/src/features/reflections/data/comment_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_comment_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/post.dart';
import 'package:refuge4serverpod/src/features/reflections/presentation/reflection_card.dart';
import 'package:refuge4serverpod/src/features/reflections/presentation/threaded_discussion_sheet.dart';
import 'package:refuge4serverpod/src/home_screen.dart';

void main() {
  test('episode 183 keeps the links published on the episode page', () {
    const study = bemaEpisode183;
    expect(currentBemaWeeklyStudy.episodeNumber, 184);
    expect(currentBemaWeeklyStudy.title, 'Revelation — Let the Games Begin');
    expect(
      currentBemaWeeklyStudy.discussionVideoUrl,
      'https://www.youtube.com/watch?v=aVsWx6MfMjc',
    );
    expect(weeklyDiscussionPost(currentBemaWeeklyStudy).id, 'bema-week-184');
    expect(study.title, 'Revelation — Seals from Scripture');
    expect(study.subtitle, 'The Return of the Horses');
    expect(study.listenUrl, 'https://www.bemadiscipleship.com/183');
    expect(study.showNotesUrl, 'https://www.bemadiscipleship.com/183');
    expect(
      study.transcriptUrl,
      'https://docs.google.com/document/d/e/2PACX-1vSGLBFW5q1hmjuBRFR2D4SkPi5tTyHoHMaHJR9AoTyFgm_FRIIxrtvfLuXTgNFnhH2c_l92fVSYXR4o/pub',
    );
    expect(study.discussionVideoUrl, 'https://www.youtube.com/watch?v=q4RSOhwDV4M');
    expect(
      study.applePodcastsUrl,
      'https://podcasts.apple.com/us/podcast/the-bema-podcast/id1148115183',
    );
    expect(study.presentationUrl, isNull);
    expect(study.gatheringLabel, 'Sundays, 7:30 PM CT');
    expect(study.callRoom, 'bema-weekly');
    expect(study.questions, hasLength(5));
    expect(study.questions.first, contains('What sticks out to me?'));

    final post = weeklyDiscussionPost(study);
    expect(post.id, 'bema-week-183');
    expect(post.isDemo, isFalse);
    expect(post.spaceKey, 'study');
    expect(post.content, isNot(contains('https://')));
    expect(post.content, contains('This week is BEMA 183, ${study.title}.'));
    expect(post.content, contains('We gather ${study.gatheringLabel}.'));
    expect(post.content, contains('1. ${study.questions.first}'));
    expect(post.content, contains('5. ${study.questions.last}'));
    expect(weeklyStudyForPostId(post.id), same(study));
    expect(weeklyStudyForPostId('post-1'), isNull);
  });

  test('a Belong compilation does not seed the weekly discussion post', () async {
    expect(kIsBemaBrand, isFalse);
    final repo = LocalPostRepository(isDevMode: false);
    final posts = await repo.getPosts(spaceKey: 'study');
    expect(posts.where((post) => post.id.startsWith('bema-week-')), isEmpty);
  });

  test('a cloud copy keeps the readable weekly body and drops last week', () async {
    final repo = LocalPostRepository(isDevMode: false);
    repo.absorbCloudPosts([
      weeklyDiscussionPost(bemaEpisode183),
      weeklyDiscussionPost(bemaEpisode184).copyWith(
        content:
            'Show notes: ${bemaEpisode184.showNotesUrl} Transcript: ${bemaEpisode184.transcriptUrl}',
      ),
    ]);
    expect(repo.findPost('bema-week-183'), isNull);
    expect(repo.findPost('bema-week-184')!.content, isNot(contains('https://')));
    expect(repo.findPost('bema-week-184')!.content, contains('Let the Games Begin'));

    repo.retainAuthoritativeSpace(spaceKey: 'study', cloudIds: const {}, pendingIds: const {});
    expect(repo.findPost('bema-week-184'), isNotNull);
  });

  test('the bema feed keeps this week and drops belong-only rows', () {
    expect(bemaKeepsFeedPost(weeklyDiscussionPost(bemaEpisode184)), isTrue);
    expect(bemaKeepsFeedPost(weeklyDiscussionPost(bemaEpisode183)), isFalse);
    expect(
      bemaKeepsFeedPost(
        Post(
          id: 'belong-prayer',
          authorName: 'Fellow Member',
          spaceKey: 'prayer',
          toneTag: '[Support]',
          content: 'Welcome to Belong on the Spectrum',
          timestamp: DateTime.utc(2026, 11, 28),
          reactions: const {},
        ),
      ),
      isFalse,
    );
    expect(
      bemaKeepsFeedPost(
        Post(
          id: 'quiet-prayer',
          authorName: 'Fellow Member',
          spaceKey: 'prayer',
          toneTag: '[Support]',
          content: 'A quiet prayer for the group.',
          timestamp: DateTime.utc(2026, 11, 28),
          reactions: const {},
        ),
      ),
      isTrue,
    );
    expect(
      bemaKeepsFeedPost(
        Post(
          id: 'general-chat-row',
          authorName: 'Fellow Member',
          spaceKey: 'general_chat',
          toneTag: '[Support]',
          content: 'Hello from another room.',
          timestamp: DateTime.utc(2026, 11, 28),
          reactions: const {},
        ),
      ),
      isFalse,
    );
  });

  testWidgets('the This Week card fits a phone and a desktop width', (tester) async {
    final overflows = <FlutterErrorDetails>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      final message = details.exceptionAsString();
      if (message.contains('overflowed') || message.contains('RenderFlex')) {
        overflows.add(details);
        return;
      }
      previous?.call(details);
    };
    addTearDown(() => FlutterError.onError = previous);

    for (final width in <double>[390, 1100]) {
      overflows.clear();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width + 80, 1000);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: width,
                child: BemaThisWeekCard(
                  study: bemaEpisode183,
                  primaryColor: const Color(0xFF2E6B56),
                  isContrast: false,
                  onJoinCall: () {},
                  onOpenDiscussion: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(overflows, isEmpty, reason: 'width $width overflowed');
      expect(find.text('Show notes'), findsOneWidget);
      expect(find.text('Transcript'), findsOneWidget);
      expect(find.textContaining('Sundays, 7:30 PM CT'), findsOneWidget);
      final notesWidth = tester.getSize(find.byKey(const Key('bema_card_show_notes'))).width;
      final appleWidth = tester.getSize(find.byKey(const Key('bema_card_apple_podcasts'))).width;
      final questionsWidth = tester.getSize(find.byKey(const Key('bema_card_questions'))).width;
      expect(appleWidth, notesWidth);
      expect(questionsWidth, notesWidth);
      final cardWidth = tester.getSize(find.byKey(const Key('bema_this_week_card'))).width;
      expect(cardWidth, lessThanOrEqualTo(width));
      expect(cardWidth, greaterThan(width - 40));
    }
  });

  testWidgets('the call card and the week post both open transcript and show notes', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              BemaThisWeekCard(
                study: bemaEpisode183,
                primaryColor: const Color(0xFF2E6B56),
                isContrast: false,
                onJoinCall: () {},
                onOpenDiscussion: () {},
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('bema_card_show_notes')), findsOneWidget);
    expect(find.byKey(const Key('bema_card_transcript')), findsOneWidget);
    expect(find.byKey(const Key('bema_card_apple_podcasts')), findsOneWidget);
    expect(find.text('Join the weekly call'), findsOneWidget);
    expect(find.textContaining('Sundays, 7:30 PM CT'), findsOneWidget);
    expect(find.text('Show notes'), findsOneWidget);
    expect(find.text('Transcript'), findsOneWidget);
    expect(find.text('Apple Podcasts'), findsOneWidget);

    final post = weeklyDiscussionPost(bemaEpisode183);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [ReflectionCard(post: post, isContrast: false, onAddReaction: (_) {})],
            ),
          ),
        ),
      ),
    );
    expect(find.byKey(const Key('bema_post_bema-week-183_show_notes')), findsOneWidget);
    expect(find.byKey(const Key('bema_post_bema-week-183_transcript')), findsOneWidget);
    expect(find.byKey(const Key('bema_post_bema-week-183_apple_podcasts')), findsOneWidget);
    expect(find.text('Discussion questions'), findsOneWidget);
    expect(find.textContaining('1. What are the problems'), findsOneWidget);
    expect(find.textContaining('https://'), findsNothing);

    await tester.tap(find.byKey(const Key('bema_post_bema-week-183_transcript')));
    await tester.pump();

    final other = Post(
      id: 'post-ordinary',
      authorName: 'Fellow Member',
      spaceKey: 'prayer',
      toneTag: '[Support]',
      content: 'A quiet hello.',
      timestamp: DateTime.utc(2026, 11, 22),
      reactions: const {},
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [ReflectionCard(post: other, isContrast: false, onAddReaction: (_) {})],
            ),
          ),
        ),
      ),
    );
    expect(find.text('Transcript'), findsNothing);
    expect(find.text('Show notes'), findsNothing);
  });

  test('a Firestore row with a generated id is still this week\'s study', () {
    const oldDump = '''
BEMA 183 — Revelation — Seals from Scripture
The Return of the Horses

Gathering: Sundays, 7:30 PM CT
Listen: https://www.bemadiscipleship.com/183
Show notes: https://www.bemadiscipleship.com/183
Transcript: https://docs.google.com/document/d/example/pub
''';
    final cloud = Post(
      id: 'firestore-week-183',
      authorName: 'Weekly Study',
      spaceKey: 'study',
      toneTag: '[Question]',
      content: oldDump,
      timestamp: DateTime.utc(2026, 11, 22, 18),
      reactions: const {},
    );
    expect(weeklyStudyForPostId(cloud.id), isNull);
    expect(weeklyStudyForPost(cloud), same(bemaEpisode183));
  });

  test('a member display name Weekly Study does not map to the auto weekly row', () {
    const memberWords = 'My own words, not the generated study intro.';
    final memberPost = Post(
      id: 'study-member-display-weekly-study',
      authorName: 'Weekly Study',
      spaceKey: 'study',
      toneTag: '[Relatable]',
      content: memberWords,
      timestamp: DateTime.utc(2026, 11, 29),
      reactions: const {},
    );
    expect(weeklyStudyForPost(memberPost), isNull);
  });

  test('inline BEMA episode mention in freeform text is not the auto weekly row', () {
    const memberWords = 'BEMA 184 was good; these are my own thoughts.';
    final memberPost = Post(
      id: 'study-member-inline-bema-mention',
      authorName: 'Weekly Study',
      spaceKey: 'study',
      toneTag: '[Relatable]',
      content: memberWords,
      timestamp: DateTime.utc(2026, 11, 29),
      reactions: const {},
    );
    expect(weeklyStudyForPost(memberPost), isNull);
  });

  testWidgets('discussion sheet keeps inline episode mention for Weekly Study author', (
    tester,
  ) async {
    const memberWords = 'BEMA 184 was good; these are my own thoughts.';
    final memberPost = Post(
      id: 'study-member-inline-bema-mention',
      authorName: 'Weekly Study',
      spaceKey: 'study',
      toneTag: '[Relatable]',
      content: memberWords,
      timestamp: DateTime.utc(2026, 11, 29),
      reactions: const {},
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          communityBrandConfigProvider.overrideWithValue(const CommunityBrandConfig.bema()),
          commentRepositoryProvider.overrideWithValue(LocalCommentRepository(isDevMode: false)),
          memberProfileProvider.overrideWith(_BemaWeeklyGuestProfile.new),
        ],
        child: MaterialApp(home: Scaffold(body: ThreadedDiscussionSheet(post: memberPost))),
      ),
    );
    await tester.pump();

    expect(find.textContaining(memberWords), findsOneWidget);
    expect(find.textContaining('Discussion questions'), findsNothing);
  });

  testWidgets('discussion sheet keeps member text when author is named Weekly Study', (
    tester,
  ) async {
    const memberWords = 'My own words, not the generated study intro.';
    final memberPost = Post(
      id: 'study-member-display-weekly-study',
      authorName: 'Weekly Study',
      spaceKey: 'study',
      toneTag: '[Relatable]',
      content: memberWords,
      timestamp: DateTime.utc(2026, 11, 29),
      reactions: const {},
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          communityBrandConfigProvider.overrideWithValue(const CommunityBrandConfig.bema()),
          commentRepositoryProvider.overrideWithValue(LocalCommentRepository(isDevMode: false)),
          memberProfileProvider.overrideWith(_BemaWeeklyGuestProfile.new),
        ],
        child: MaterialApp(home: Scaffold(body: ThreadedDiscussionSheet(post: memberPost))),
      ),
    );
    await tester.pump();

    expect(find.textContaining(memberWords), findsOneWidget);
    expect(find.textContaining('Discussion questions'), findsNothing);
  });

  testWidgets('the home feed paints the structured post, not the stored URL dump', (tester) async {
    const oldDump = '''
BEMA 183 — Revelation — Seals from Scripture
The Return of the Horses

Gathering: Sundays, 7:30 PM CT
Listen: https://www.bemadiscipleship.com/183
Show notes: https://www.bemadiscipleship.com/183
Transcript: https://docs.google.com/document/d/example/pub
Discussion video: https://www.youtube.com/watch?v=q4RSOhwDV4M
Apple Podcasts: https://podcasts.apple.com/us/podcast/the-bema-podcast/id1148115183
''';
    for (final width in <double>[390, 1280]) {
      final repository = LocalPostRepository(isDevMode: false);
      await repository.getPosts(spaceKey: 'study');
      repository.absorbCloudPosts([
        Post(
          id: 'firestore-week-183',
          authorName: 'Weekly Study',
          spaceKey: 'study',
          toneTag: '[Question]',
          content: oldDump,
          timestamp: DateTime.utc(2026, 11, 22, 18),
          reactions: const {},
        ),
        weeklyDiscussionPost(currentBemaWeeklyStudy).copyWith(
          content:
              'Show notes: ${currentBemaWeeklyStudy.showNotesUrl} Transcript: ${currentBemaWeeklyStudy.transcriptUrl}',
        ),
      ]);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 1800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            postRepositoryProvider.overrideWithValue(repository),
            communityBrandConfigProvider.overrideWithValue(const CommunityBrandConfig.bema()),
          ],
          child: MaterialApp(
            home: RefugeHomeScreen(repository: repository, initialSpace: 'study'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('This week is BEMA 184'), findsWidgets);
      expect(find.textContaining('Listen: https://'), findsNothing);
      expect(find.textContaining('BEMA 183 —'), findsNothing);

      final listen = tester.getSize(find.byKey(const Key('bema_card_listen')));
      final transcript = tester.getSize(find.byKey(const Key('bema_card_transcript')));
      final questions = tester.getSize(find.byKey(const Key('bema_card_questions')));
      expect(transcript.width, listen.width);
      expect(questions.width, listen.width);
      expect(listen.width, greaterThan(width == 390 ? 120 : 200));
    }
  });

  testWidgets('Join the weekly call opens the lobby for bema-weekly', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = LocalPostRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          postRepositoryProvider.overrideWithValue(repository),
          communityBrandConfigProvider.overrideWithValue(const CommunityBrandConfig.bema()),
        ],
        child: MaterialApp(home: RefugeHomeScreen(repository: repository)),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('bema_weekly_join_call')));
    await tester.pumpAndSettle();
    expect(find.text('Weekly call'), findsOneWidget);
    expect(find.byKey(const Key('bema_call_welcome')), findsOneWidget);
    expect(find.byKey(const Key('group_call_name_field')), findsNothing);
  });

  test('the subheader uses the same room name as the space header', () {
    expect(
      homeSpaceTitle(const CommunityBrandConfig.belong(), 'prayer'),
      'Prayer Sanctuary',
    );
    expect(homeSpaceTitle(const CommunityBrandConfig.bema(), 'prayer'), 'Prayer');
    expect(homeSpaceTitle(const CommunityBrandConfig.bema(), 'study'), 'Weekly Study');
  });

  testWidgets('bema home subheader says Prayer, not Prayer Sanctuary', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1400);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = LocalPostRepository(isDevMode: false);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          postRepositoryProvider.overrideWithValue(repository),
          communityBrandConfigProvider.overrideWithValue(const CommunityBrandConfig.bema()),
        ],
        child: MaterialApp(
          home: RefugeHomeScreen(repository: repository, initialSpace: 'prayer'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.widget<Text>(find.byKey(const Key('space_room_title'))).data, 'Prayer');
    expect(find.text('This space · Prayer'), findsOneWidget);
    expect(find.text('This space · Prayer Sanctuary'), findsNothing);
  });

  test('default home space is Weekly Study on Bema and Prayer on Belong', () {
    expect(defaultHomeSpace(const CommunityBrandConfig.belong()), 'prayer');
    expect(defaultHomeSpace(const CommunityBrandConfig.bema()), 'study');
  });

  test(
    'Bema public rooms hide older posts, but Saved for Later keeps them',
    () {
      final oldPrayer = Post(
        id: 'saved-old-prayer',
        authorName: 'Ada',
        spaceKey: 'prayer',
        toneTag: '[Prayer Request]',
        content: 'Please pray for rest.',
        timestamp: DateTime.utc(2026, 11, 1),
        reactions: const {},
        isSaved: true,
      );
      final current = Post(
        id: 'current-prayer',
        authorName: 'Ada',
        spaceKey: 'prayer',
        toneTag: '[Prayer Request]',
        content: 'Grateful today.',
        timestamp: DateTime.utc(2026, 12, 1),
        reactions: const {},
      );
      const bema = CommunityBrandConfig.bema();
      const belong = CommunityBrandConfig.belong();
      expect(
        visibleHomeFeedPosts(
          brand: belong,
          selectedSpace: 'prayer',
          queried: [oldPrayer, current],
        ).map((post) => post.id),
        ['saved-old-prayer', 'current-prayer'],
      );
      expect(
        visibleHomeFeedPosts(
          brand: bema,
          selectedSpace: 'prayer',
          queried: [oldPrayer, current],
        ).map((post) => post.id),
        ['current-prayer'],
      );
      expect(
        visibleHomeFeedPosts(
          brand: bema,
          selectedSpace: 'saved_for_later',
          queried: [oldPrayer, current],
        ).map((post) => post.id),
        ['saved-old-prayer', 'current-prayer'],
      );
    },
  );

  test('opening the weekly discussion clears an active tone filter', () {
    final filter = ValueNotifier('Prayer Request');
    addTearDown(filter.dispose);
    String? space;
    final highlighted = ValueNotifier<String?>(null);
    addTearDown(highlighted.dispose);
    openBemaWeeklyDiscussion(
      activeFilter: filter,
      selectSpace: (key) => space = key,
      highlightedPostId: highlighted,
      study: currentBemaWeeklyStudy,
    );
    expect(filter.value, 'All');
    expect(space, currentBemaWeeklyStudy.spaceKey);
    expect(highlighted.value, currentBemaWeeklyStudy.discussionPostId);
  });

  test(
    'a generated-id cloud row for this week is reused instead of a second post',
    () async {
      final generated = Post(
        id: 'firestore-week-184',
        authorName: 'Weekly Study',
        spaceKey: 'study',
        toneTag: '[Question]',
        content: 'BEMA 184 — Revelation — Let the Games Begin\nListen: https://example.test/184',
        timestamp: DateTime.utc(2026, 12, 1, 18),
        reactions: const {'pray': 2},
      );
      final repository = LocalPostRepository(
        isDevMode: false,
        initialPosts: [generated],
      );
      repository.applyWeeklyDiscussionMaintenance();
      final posts = await repository.getPosts(spaceKey: 'study');
      final week = posts
          .where(
            (post) =>
                weeklyStudyForPost(post)?.episodeNumber ==
                currentBemaWeeklyStudy.episodeNumber,
          )
          .toList();
      expect(week, hasLength(1));
      expect(week.single.id, 'firestore-week-184');
      expect(week.single.reactions['pray'], 2);
    },
  );

  test(
    'a saved earlier weekly post stays in Saved for Later after stale cleanup',
    () async {
      final stale = weeklyDiscussionPost(bemaEpisode183)
          .copyWith(isSaved: true);
      final repository = LocalPostRepository(
        isDevMode: false,
        initialPosts: [stale],
      );
      repository.applyWeeklyDiscussionMaintenance();
      repository.absorbCloudPosts([stale]);
      // Avoid getSavedPosts(): hydration can hang on SharedPreferences in this
      // unit test. The in-memory bookmark and row are enough to prove the fix.
      final kept = repository.findPost('bema-week-183');
      expect(kept, isNotNull);
      expect(repository.isPostSaved('bema-week-183'), isTrue);
      expect(bemaKeepsFeedPost(kept!), isFalse);
    },
  );

  testWidgets('Bema search still shows study links on the weekly card', (
    tester,
  ) async {
    final post = weeklyDiscussionPost(currentBemaWeeklyStudy);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          communityBrandConfigProvider.overrideWithValue(
            const CommunityBrandConfig.bema(),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                ReflectionCard(
                  post: post,
                  isContrast: false,
                  onAddReaction: (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('Transcript'), findsOneWidget);
    expect(find.text('Show notes'), findsOneWidget);
  });

  testWidgets(
    'the home feed can hide study links when the This Week card is already shown',
    (tester) async {
      final post = weeklyDiscussionPost(currentBemaWeeklyStudy);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            communityBrandConfigProvider.overrideWithValue(
              const CommunityBrandConfig.bema(),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: ListView(
                children: [
                  ReflectionCard(
                    post: post,
                    isContrast: false,
                    onAddReaction: (_) {},
                    hideDuplicateWeeklyLinks: true,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(find.text('Transcript'), findsNothing);
      expect(find.text('Show notes'), findsNothing);
    },
  );
}

class _BemaWeeklyGuestProfile extends MemberProfileNotifier {
  @override
  MemberProfile build() => const MemberProfile.guest();
}
