import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/core/build/build_identity.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/features/about/presentation/about_build_stamp.dart';
import 'package:refuge4serverpod/src/features/about/presentation/about_refuge_dialog.dart';
import 'package:refuge4serverpod/src/features/bema_weekly/bema_this_week_card.dart';
import 'package:refuge4serverpod/src/features/bema_weekly/bema_weekly_post_body.dart';
import 'package:refuge4serverpod/src/features/fellowship_spaces/domain/fellowship_space.dart';
import 'package:refuge4serverpod/src/features/group_call/presentation/group_call_lobby.dart';
import 'package:refuge4serverpod/src/features/notifications/domain/direct_message_push_policy.dart';
import 'package:refuge4serverpod/src/features/reflections/presentation/tone_filter_row.dart';
import 'package:refuge4serverpod/src/features/bema_weekly/bema_weekly_study.dart';
import 'package:refuge4serverpod/src/features/branding/domain/community_brand_config.dart';
import 'package:refuge4serverpod/src/features/branding/presentation/brand_config_provider.dart';
import 'package:refuge4serverpod/src/features/messages/data/direct_message_mailbox.dart';
import 'package:refuge4serverpod/src/features/messages/data/direct_message_providers.dart';
import 'package:refuge4serverpod/src/features/messages/domain/message_thread.dart';
import 'package:refuge4serverpod/src/features/messages/presentation/belong_messages_view.dart';
import 'package:refuge4serverpod/src/features/messages/presentation/calm_notifications_view.dart';
import 'package:refuge4serverpod/src/features/notifications/domain/belong_notification.dart';
import 'package:refuge4serverpod/src/features/notifications/presentation/notifications_controller.dart';
import 'package:refuge4serverpod/src/features/profile/domain/member_profile.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/post_repository.dart';
import 'package:refuge4serverpod/src/home_screen.dart';

const _belongNotificationSnippets = <String>[
  'Welcome to Belong',
  'Markan Chiasms',
  'Prayer & Healing',
  'Sensory Friendly Worship',
  'Psalm 23 Meditations',
  'Sarah L.',
  'Elena R.',
  'David M.',
  'Pastor Thomas',
  'Calm Notification Preferences',
];

const _belongMessageSnippets = <String>[
  'Belong on the Spectrum',
  'Welcome to Belong',
  'Marty & Community Team Fellowship',
  'Marty & Community Team',
  'Sensory Game Night Group',
  'Sensory Game Night',
  'Silent Co-Presence Fellowship Group',
  'Silent Co-Presence',
  'Calm Batched Digest is Active',
  'Calm Batched Digest',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  BelongNotification realNotice() => BelongNotification(
    id: 'bema-note-1',
    type: BelongNotificationType.reply,
    authorName: 'Fellow Member',
    postTitle: 'Revelation — Let the Games Begin',
    timestamp: DateTime.utc(2026, 11, 28, 18),
  );

  MessageThread realThread() => MessageThread(
    id: 'thread-sunday',
    participantName: 'Fellow Member',
    avatarInitials: 'FM',
    previewSnippet: 'See you Sunday for the episode.',
    lastActivity: DateTime.utc(2026, 11, 28, 18),
  );

  test('bema tone filters, spaces, and push stay brand-specific', () {
    final tones = toneFiltersForBrand(bema: true);
    expect(tones, isNot(contains('[Special Interest Infodump]')));
    expect(tones, isNot(contains('[Autism & Faith Meme]')));
    expect(toneTagLabel('[Question]', bema: true), 'Question');
    expect(toneTagLabel('[Question]', bema: false), '[Question]');
    expect(toneFiltersForBrand(bema: false), contains('[Autism & Faith Meme]'));
    expect(bemaFeedSpaces().map((item) => item.slug), ['prayer', 'study', 'resources_videos']);
    expect(directMessagePushEnabledForBrand(bema: true), isFalse);
  });

  test('the next gathering names this Sunday and rolls after 7:30 PM CT', () {
    expect(
      bemaNextGatheringLabel(DateTime.utc(2026, 11, 28, 19, 19)),
      'Sunday, Nov 29, 7:30 PM CT',
    );
    expect(bemaNextGatheringLabel(DateTime.utc(2026, 11, 30, 1, 30)), 'Sunday, Nov 29, 7:30 PM CT');
    expect(bemaNextGatheringLabel(DateTime.utc(2026, 11, 30, 1, 31)), 'Sunday, Dec 6, 7:30 PM CT');
    expect(bemaNextGatheringLabel(DateTime.utc(2026, 7, 4, 18)), 'Sunday, Jul 5, 7:30 PM CT');
  });

  test('seed filters drop belong demo rows and keep a real one', () {
    final notice = realNotice();
    final thread = realThread();
    expect(isBelongSeedNotification(kInitialNotifications.first), isTrue);
    expect(isBelongSeedNotification(notice), isFalse);
    expect(
      notificationsForBrand(
        notifications: [...kInitialNotifications, notice],
        bema: true,
      ).map((item) => item.id),
      [notice.id],
    );
    expect(
      notificationsForBrand(notifications: kInitialNotifications, bema: false),
      kInitialNotifications,
    );

    final samples = MessageThread.sampleThreads();
    expect(samples, isNotEmpty);
    expect(samples.every(isBelongSeedThread), isTrue);
    expect(isBelongSeedThread(thread), isFalse);
    expect(threadsForBrand(threads: [...samples, thread], bema: true).map((item) => item.id), [
      thread.id,
    ]);
    expect(threadsForBrand(threads: samples, bema: false), samples);
  });

  test('a real conversation that says belong is not treated as a seed', () {
    final thread = realThread().copyWith(previewSnippet: 'I feel like I belong here.');
    expect(isBelongSeedThread(thread), isFalse);
    expect(threadsForBrand(threads: [thread], bema: true).map((item) => item.id), [thread.id]);

    final notice = realNotice().copyWith(commentSnippet: 'I feel like I belong here.');
    expect(isBelongSeedNotification(notice), isFalse);
    expect(notificationsForBrand(notifications: [notice], bema: true).map((item) => item.id), [
      notice.id,
    ]);
  });

  testWidgets('bema home hides duplicate weekly links until text scale passes 1.3', (tester) async {
    final repository = LocalPostRepository(isDevMode: false);
    repository.applyWeeklyDiscussionMaintenance();
    await repository.getPosts(spaceKey: 'study');
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 1400);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const transcript = Key('bema_post_bema-week-184_transcript');

    Future<void> pumpAt(double scale) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            communityBrandConfigProvider.overrideWithValue(const CommunityBrandConfig.bema()),
            postRepositoryProvider.overrideWithValue(repository),
            appFlavorProvider.overrideWithValue(AppFlavor.dev),
          ],
          child: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: MaterialApp(
              theme: ThemeData.dark(),
              home: RefugeHomeScreen(repository: repository),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pumpAt(1);
    expect(find.byKey(transcript), findsNothing);
    await pumpAt(1.5);
    expect(find.byKey(transcript), findsOneWidget);
  });

  testWidgets('the weekly post is announced once', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: BemaWeeklyPostBody(
                study: bemaEpisode184,
                postId: 'bema-week-184',
                isContrast: false,
              ),
            ),
          ),
        ),
      );

      // The test binding still publishes semantics on this owner.
      // ignore: deprecated_member_use
      final root = tester.binding.pipelineOwner.semanticsOwner?.rootSemanticsNode;
      var mentions = 0;
      void visit(SemanticsNode node) {
        if (node.label.contains('This week is BEMA 184')) mentions++;
        node.visitChildren((child) {
          visit(child);
          return true;
        });
      }

      visit(root!);
      expect(mentions, 1);
      expect(find.textContaining('This week is BEMA 184'), findsOneWidget);
    } finally {
      handle.dispose();
    }
  });

  test('bema dev starts with an empty bell', () {
    final container = ProviderContainer(
      overrides: [
        appFlavorProvider.overrideWithValue(AppFlavor.dev),
        communityBrandConfigProvider.overrideWithValue(const CommunityBrandConfig.bema()),
        memberProfileProvider.overrideWith(_GuestProfile.new),
      ],
    );
    addTearDown(container.dispose);

    expect(container.read(belongNotificationsProvider), isEmpty);
    expect(container.read(unreadNotificationCountProvider), 0);
    expect(container.read(filteredNotificationsProvider), isEmpty);
  });

  test('bema hides injected belong seeds and keeps a real notice', () {
    final notice = realNotice();
    final container = ProviderContainer(
      overrides: [
        communityBrandConfigProvider.overrideWithValue(const CommunityBrandConfig.bema()),
        memberProfileProvider.overrideWith(_GuestProfile.new),
        belongNotificationsProvider.overrideWith(
          () => BelongNotificationsNotifier(initialList: [...kInitialNotifications, notice]),
        ),
      ],
    );
    addTearDown(container.dispose);

    expect(container.read(filteredNotificationsProvider).map((item) => item.id), [notice.id]);
    expect(container.read(unreadNotificationCountProvider), 1);
  });

  testWidgets('bema notifications show an empty state without belong seeds', (tester) async {
    await tester.pumpWidget(_notificationsApp(brand: const CommunityBrandConfig.bema()));
    await tester.pumpAndSettle();

    expect(find.textContaining('No notifications yet'), findsOneWidget);
    expect(find.text('Mark all read'), findsNothing);
    expect(find.textContaining('delivered gently'), findsNothing);
    expect(find.byKey(const Key('notification-preferences-button')), findsNothing);
    for (final snippet in _belongNotificationSnippets) {
      expect(find.textContaining(snippet), findsNothing, reason: snippet);
    }
  });

  testWidgets('bema notifications keep a real notice and hide injected seeds', (tester) async {
    final notice = realNotice();
    await tester.pumpWidget(
      _notificationsApp(
        brand: const CommunityBrandConfig.bema(),
        notifications: [...kInitialNotifications, notice],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Revelation — Let the Games Begin'), findsOneWidget);
    expect(find.textContaining('No notifications yet'), findsNothing);
    for (final snippet in _belongNotificationSnippets) {
      expect(find.textContaining(snippet), findsNothing, reason: snippet);
    }
  });

  testWidgets('belong notifications still show the demo seeds', (tester) async {
    await tester.pumpWidget(_notificationsApp(brand: const CommunityBrandConfig.belong()));
    await tester.pumpAndSettle();

    expect(find.textContaining('Markan Chiasms'), findsOneWidget);
    expect(find.textContaining('Welcome to Belong'), findsWidgets);
    expect(find.byTooltip('Calm Notification Preferences'), findsOneWidget);
    expect(find.textContaining('No notifications yet'), findsNothing);
  });

  testWidgets('bema messages show an empty state without belong seeds', (tester) async {
    await tester.pumpWidget(_messagesApp(brand: const CommunityBrandConfig.bema()));
    await tester.pumpAndSettle();

    expect(find.textContaining('No messages yet'), findsOneWidget);
    expect(find.textContaining('0 conversation'), findsNothing);
    expect(find.text('Conversations'), findsOneWidget);
    for (final snippet in _belongMessageSnippets) {
      expect(find.textContaining(snippet), findsNothing, reason: snippet);
    }
  });

  testWidgets('bema Messages tab hides belong seed conversations', (tester) async {
    final repository = LocalPostRepository(isDevMode: false);
    repository.applyWeeklyDiscussionMaintenance();
    await repository.getPosts(spaceKey: 'study');
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 1400);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          communityBrandConfigProvider.overrideWithValue(const CommunityBrandConfig.bema()),
          postRepositoryProvider.overrideWithValue(repository),
          appFlavorProvider.overrideWithValue(AppFlavor.dev),
          directMessageMailboxOverrideProvider.overrideWithValue(InMemoryDirectMessageMailbox()),
        ],
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: RefugeHomeScreen(repository: repository),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Messages'));
    await tester.pumpAndSettle();

    expect(find.byType(BelongMessagesView), findsOneWidget);
    expect(find.textContaining('No messages yet'), findsOneWidget);
    for (final snippet in _belongMessageSnippets) {
      expect(find.textContaining(snippet), findsNothing, reason: snippet);
    }
  });

  testWidgets('bema messages keep a real conversation and hide injected seeds', (tester) async {
    final thread = realThread();
    await tester.pumpWidget(
      _messagesApp(
        brand: const CommunityBrandConfig.bema(),
        threads: [...MessageThread.sampleThreads(), thread],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Fellow Member'), findsWidgets);
    expect(find.textContaining('See you Sunday for the episode.'), findsOneWidget);
    expect(find.textContaining('No messages yet'), findsNothing);
    for (final snippet in _belongMessageSnippets) {
      expect(find.textContaining(snippet), findsNothing, reason: snippet);
    }
  });

  testWidgets('belong messages still show the demo conversations', (tester) async {
    await tester.pumpWidget(_messagesApp(brand: const CommunityBrandConfig.belong()));
    await tester.pumpAndSettle();

    expect(find.textContaining('Welcome to Belong on the Spectrum'), findsOneWidget);
    expect(find.textContaining('Calm Batched Digest is Active'), findsOneWidget);
    expect(find.text('Sensory Game Night Group'), findsOneWidget);
  });

  testWidgets('the weekly card names Sunday, Nov 29 for the demo clock', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BemaThisWeekCard(
            study: bemaEpisode184,
            primaryColor: const Color(0xFF2EA4F9),
            isContrast: false,
            showCalendarDate: true,
            calendarNow: DateTime.utc(2026, 11, 28, 19, 19),
            onJoinCall: () {},
            onOpenDiscussion: () {},
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Sunday, Nov 29, 7:30 PM CT'), findsOneWidget);
    expect(find.text('The Olympic Format · Sundays, 7:30 PM CT'), findsNothing);
    expect(find.text('Listen & show notes'), findsOneWidget);
    expect(find.text('Apple Podcasts'), findsNothing);
    expect(find.text('THIS WEEK · BEMA 184'), findsOneWidget);
  });

  testWidgets('bema about replaces the dev stamp with a demo label', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          communityBrandConfigProvider.overrideWithValue(const CommunityBrandConfig.bema()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showAboutRefugeDialog(
                  context,
                  primaryColor: const Color(0xFF2EA4F9),
                  isContrast: false,
                  buildIdentity: const BuildIdentity(),
                  loadVersion: () async =>
                      const AppVersionLabel(version: '0.9.9', buildNumber: '9990'),
                ),
                child: const Text('Open About'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open About'));
    await tester.pumpAndSettle();

    expect(find.text('About BEMA Discussion Group'), findsWidgets);
    expect(find.text('A small group that discusses the BEMA podcast together.'), findsOneWidget);
    expect(find.textContaining('fearfully and wonderfully made'), findsNothing);
    expect(find.textContaining('Vote & Feedback'), findsNothing);
    expect(find.text('Diagnostics & Logs'), findsNothing);
    expect(find.text('Sensory Theme Palettes:'), findsNothing);
    expect(find.textContaining('Sensory Font Scaling'), findsNothing);
    expect(find.textContaining('Sensory'), findsNothing);
    expect(find.text('High Contrast Mode'), findsOneWidget);
    expect(find.textContaining('Source: dev'), findsNothing);
    expect(find.textContaining('Build time: unknown'), findsNothing);
    expect(find.textContaining('v0.9.9'), findsNothing);
    expect(find.textContaining('Version:'), findsNothing);
  });

  testWidgets('belong about still shows the build stamp', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          communityBrandConfigProvider.overrideWithValue(const CommunityBrandConfig.belong()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showAboutRefugeDialog(
                  context,
                  primaryColor: Colors.teal,
                  isContrast: false,
                  buildIdentity: const BuildIdentity(),
                  loadVersion: () async => AppVersionLabel.unknown,
                ),
                child: const Text('Open About'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open About'));
    await tester.pumpAndSettle();

    expect(find.text('Source: dev'), findsOneWidget);
    expect(find.text('Build time: unknown'), findsOneWidget);
    expect(find.text('Sensory Theme Palettes:'), findsOneWidget);
    expect(find.textContaining('Sensory Font Scaling'), findsOneWidget);
    expect(find.text('Diagnostics & Logs'), findsOneWidget);
    expect(find.textContaining('fearfully and wonderfully made'), findsOneWidget);
    expect(find.text('A small group that discusses the BEMA podcast together.'), findsNothing);
  });

  testWidgets('bema weekly call hides the engineering preview', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          communityBrandConfigProvider.overrideWithValue(const CommunityBrandConfig.bema()),
        ],
        child: MaterialApp(
          home: GroupCallLobbyPage(
            displayName: 'Fellow Member',
            initialCallId: 'bema-weekly',
            tokenClientFactory: () => null,
            onReady: (
              context, {
              required room,
              required credentials,
              required displayName,
              required tokenClient,
            }) async {},
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Weekly call'), findsOneWidget);
    expect(find.textContaining('Sunday discussion, about an hour'), findsOneWidget);
    expect(find.text('Join'), findsOneWidget);
    expect(find.byKey(const Key('group_call_name_field')), findsNothing);
    expect(find.textContaining('40-minute'), findsNothing);
    expect(find.text('Revoke my guest links for this call'), findsNothing);
    await tester.tap(find.text('Host options'));
    await tester.pumpAndSettle();
    expect(find.text('Revoke my guest links for this call'), findsOneWidget);
  });

  testWidgets('bema home hides Sensory Themes and shows the gathering date', (tester) async {
    final repository = LocalPostRepository(isDevMode: false);
    repository.applyWeeklyDiscussionMaintenance();
    await repository.getPosts(spaceKey: 'study');
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 1400);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          communityBrandConfigProvider.overrideWithValue(const CommunityBrandConfig.bema()),
          postRepositoryProvider.overrideWithValue(repository),
          appFlavorProvider.overrideWithValue(AppFlavor.dev),
        ],
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: RefugeHomeScreen(repository: repository),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('Sensory Themes'), findsNothing);
    expect(find.byTooltip('High contrast'), findsOneWidget);
    expect(find.byTooltip('About BEMA Discussion Group'), findsOneWidget);
    expect(find.byKey(const Key('bema_weekly_gathering_date')), findsOneWidget);
    expect(find.text('The Olympic Format · Sundays, 7:30 PM CT'), findsNothing);
    expect(find.text('Listen & show notes'), findsOneWidget);
    expect(find.text('Apple Podcasts'), findsNothing);
    expect(find.text('[Question]'), findsNothing);
    expect(find.text('Question'), findsWidgets);
    expect(find.textContaining('Gathered in peace • 1 reflection'), findsOneWidget);
    expect(find.textContaining('2 reflection'), findsNothing);
  });
}

class _GuestProfile extends MemberProfileNotifier {
  @override
  MemberProfile build() => const MemberProfile.guest();
}

Widget _notificationsApp({
  required CommunityBrandConfig brand,
  List<BelongNotification>? notifications,
}) => ProviderScope(
  overrides: [
    communityBrandConfigProvider.overrideWithValue(brand),
    appFlavorProvider.overrideWithValue(AppFlavor.dev),
    memberProfileProvider.overrideWith(_GuestProfile.new),
    directMessageMailboxOverrideProvider.overrideWithValue(InMemoryDirectMessageMailbox()),
    if (notifications != null)
      belongNotificationsProvider.overrideWith(
        () => BelongNotificationsNotifier(initialList: notifications),
      ),
  ],
  child: const MaterialApp(home: CalmNotificationsView()),
);

Widget _messagesApp({required CommunityBrandConfig brand, List<MessageThread>? threads}) =>
    ProviderScope(
      overrides: [
        communityBrandConfigProvider.overrideWithValue(brand),
        appFlavorProvider.overrideWithValue(AppFlavor.dev),
        directMessageMailboxOverrideProvider.overrideWithValue(InMemoryDirectMessageMailbox()),
      ],
      child: MaterialApp(
        home: Scaffold(body: BelongMessagesView(initialThreads: threads)),
      ),
    );
