import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/features/about/presentation/about_refuge_dialog.dart';
import 'package:refuge4serverpod/src/features/auth/presentation/sign_in_recovery_panel.dart';
import 'package:refuge4serverpod/src/features/auth/presentation/simple_sign_in_screen.dart';
import 'package:refuge4serverpod/src/features/bema_weekly/bema_weekly_study.dart';
import 'package:refuge4serverpod/src/features/branding/domain/community_brand_config.dart';
import 'package:refuge4serverpod/src/features/branding/presentation/brand_config_provider.dart';
import 'package:refuge4serverpod/src/features/navigation/presentation/large_font_home_layout.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/feed_sort_option.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/post.dart';
import 'package:refuge4serverpod/src/features/reflections/presentation/reflection_composer.dart';
import 'package:refuge4serverpod/src/home_screen.dart';

Post _prayer({
  required String id,
  required String content,
  required DateTime timestamp,
  Map<String, int> reactions = const {},
}) => Post(
  id: id,
  authorName: 'Fellow Member',
  spaceKey: 'prayer',
  toneTag: '[Prayer Request]',
  content: content,
  timestamp: timestamp,
  reactions: reactions,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bema room count drops rows the feed hides', () {
    final posts = [
      _prayer(
        id: 'old',
        content: 'A note from before the demo.',
        timestamp: DateTime.utc(2026, 10, 25),
        reactions: const {'pray': 4},
      ),
      _prayer(
        id: 'other-brand',
        content: 'Welcome to Belong on the Spectrum.',
        timestamp: DateTime.utc(2026, 11, 28),
        reactions: const {'pray': 9},
      ),
      _prayer(
        id: 'kept',
        content: 'Praying with the group this Sunday.',
        timestamp: DateTime.utc(2026, 11, 28),
        reactions: const {'pray': 2},
      ),
    ];

    expect(
      bemaVisibleRoomCountLine(posts),
      'Gathered in peace • 1 reflection shared with 2 care affirmations.',
    );
    expect(bemaVisibleRoomCountLine(const <Post>[]), isNull);
  });

  testWidgets('bema prayer room count matches the visible list', (tester) async {
    final repository = LocalPostRepository(
      isDevMode: false,
      initialPosts: [
        _prayer(
          id: 'old',
          content: 'A note from before the demo.',
          timestamp: DateTime.utc(2026, 10, 25),
        ),
        _prayer(
          id: 'other-brand',
          content: 'Welcome to Belong on the Spectrum — demo seed.',
          timestamp: DateTime.utc(2026, 11, 28),
        ),
        _prayer(
          id: 'kept',
          content: 'Praying with the group this Sunday.',
          timestamp: DateTime.utc(2026, 11, 28),
          reactions: const {'pray': 2},
        ),
      ],
    );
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
          home: RefugeHomeScreen(repository: repository, initialSpace: 'prayer'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Praying with the group this Sunday.'), findsOneWidget);
    expect(find.textContaining('A note from before the demo.'), findsNothing);
    expect(find.textContaining('Belong on the Spectrum'), findsNothing);
    expect(
      find.text('Gathered in peace • 1 reflection shared with 2 care affirmations.'),
      findsOneWidget,
    );
    expect(find.textContaining('3 reflection'), findsNothing);
  });

  testWidgets('bema composer uses a neutral group hint', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          communityBrandConfigProvider.overrideWithValue(const CommunityBrandConfig.bema()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ReflectionComposer(
              selectedSpace: 'prayer',
              primaryColor: const Color(0xFF2EA4F9),
              isContrast: false,
              onSubmit: ({
                required String content,
                required String toneTag,
                String? specialInterestTag,
                String? imageUrl,
              }) async => PostPublishStatus.confirmed,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Share an unhurried thought in this group...'), findsOneWidget);
    expect(find.textContaining('#Prayer Sanctuary'), findsNothing);
    expect(find.textContaining('Prayer Sanctuary'), findsNothing);
  });

  testWidgets('belong composer still names the room', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          communityBrandConfigProvider.overrideWithValue(const CommunityBrandConfig.belong()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ReflectionComposer(
              selectedSpace: 'prayer',
              primaryColor: Colors.teal,
              isContrast: false,
              onSubmit: ({
                required String content,
                required String toneTag,
                String? specialInterestTag,
                String? imageUrl,
              }) async => PostPublishStatus.confirmed,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(
      find.text('Share an unhurried thought in the Prayer Sanctuary space...'),
      findsOneWidget,
    );
    expect(find.text('Share an unhurried thought in this group...'), findsNothing);
  });

  testWidgets('bema about does not mention Vote & Feedback', (tester) async {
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
                  onOpenFeedback: () {},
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

    expect(find.textContaining('Vote & Feedback'), findsNothing);
    expect(find.text('Community Support & Feedback:'), findsNothing);
  });

  testWidgets('bema large-text menu hides Vote & Feedback', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          communityBrandConfigProvider.overrideWithValue(const CommunityBrandConfig.bema()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: LargeFontHomeDrawer(
              spaceTitle: 'Prayer',
              selectedSpace: 'prayer',
              feedSelected: true,
              spacesSelected: false,
              activeFilter: 'All',
              activeSort: FeedSortOption.latest,
              isContrast: false,
              primaryColor: const Color(0xFF2EA4F9),
              showWelcome: false,
              welcomeTitle: 'Welcome',
              welcomeMessage: 'Listen together.',
              gatheringSummary: null,
              showVote: false,
              onSelectFeed: () {},
              onSelectSpaces: () {},
              onSelectSpace: (_) {},
              onSelectFilter: (_) {},
              onSelectSort: (_) {},
              onOpenVote: () {},
              onOpenAbout: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Vote & Feedback'), findsNothing);
    expect(find.text('About'), findsOneWidget);
    expect(find.text('Prayer'), findsWidgets);
  });

  testWidgets('belong large-text menu still lists Vote & Feedback', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: LargeFontHomeDrawer(
              spaceTitle: 'Prayer Sanctuary',
              selectedSpace: 'prayer',
              feedSelected: true,
              spacesSelected: false,
              activeFilter: 'All',
              activeSort: FeedSortOption.latest,
              isContrast: false,
              primaryColor: Color(0xFF1B2A4A),
              showWelcome: false,
              welcomeTitle: 'Welcome',
              welcomeMessage: 'A quiet room.',
              gatheringSummary: null,
              onSelectFeed: _noop,
              onSelectSpaces: _noop,
              onSelectSpace: _noopSpace,
              onSelectFilter: _noopFilter,
              onSelectSort: _noopSort,
              onOpenVote: _noop,
              onOpenAbout: _noop,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Vote & Feedback'), findsOneWidget);
  });

  testWidgets('offline sign-in shows the forgot-password link once', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: SimpleSignInScreen(firebaseReady: false))),
    );
    await tester.pumpAndSettle();

    expect(find.text('Forgot your password?'), findsOneWidget);
    expect(find.byKey(const Key('sign_in_forgot_password')), findsOneWidget);
  });

  testWidgets('firebase sign-in footer does not add a second forgot-password link', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              TextButton(onPressed: () {}, child: const Text('Forgot password?')),
              firebaseSignInRecoveryFooter(
                canUseAppWhileWaiting: true,
                bema: true,
                onForgotPassword: () {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Forgot password?'), findsOneWidget);
    expect(find.text('Forgot your password?'), findsNothing);
    expect(find.byKey(const Key('sign_in_forgot_password')), findsNothing);
    expect(
      find.text('We email a BEMA Discussion Group link to choose a new password.'),
      findsOneWidget,
    );
    expect(find.text('We email you a link to choose a new password.'), findsNothing);
  });

  testWidgets('recovery panel can still offer the only forgot-password link', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SignInRecoveryPanel(
            canUseAppWhileWaiting: false,
            showForgotPasswordButton: true,
            onForgotPassword: () => taps++,
          ),
        ),
      ),
    );

    expect(find.text('Forgot your password?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('sign_in_forgot_password')));
    expect(taps, 1);
  });
}

void _noop() {}

void _noopSpace(String _) {}

void _noopFilter(String _) {}

void _noopSort(FeedSortOption _) {}
