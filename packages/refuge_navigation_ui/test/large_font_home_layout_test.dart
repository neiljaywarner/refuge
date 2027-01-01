import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_navigation_ui/refuge_navigation_ui.dart';

void main() {
  test('large-font helpers keep the Belong 1.0 threshold and labels', () {
    expect(kLargeFontHomeLayoutThreshold, 1.3);
    expect(useLargeFontHomeLayout(1.3), isFalse);
    expect(useLargeFontHomeLayout(1.31), isTrue);
    expect(thisSpaceSectionLabel('Quiet Room'), 'This space · Quiet Room');
    expect(thisSpaceSectionLabel('  '), 'This space');
    expect(allSpacesSectionLabel, 'All Spaces');
  });

  testWidgets('drawer lists Belong 1.0 destinations and welcome copy', (tester) async {
    var openedFeed = false;
    var openedSpaces = false;
    var openedVote = false;
    var openedAbout = false;

    await _pumpDrawer(
      tester,
      onSelectFeed: () => openedFeed = true,
      onSelectSpaces: () => openedSpaces = true,
      onOpenVote: () => openedVote = true,
      onOpenAbout: () => openedAbout = true,
    );

    expect(find.byKey(const Key('large_font_home_drawer')), findsOneWidget);
    expect(find.text('Quiet Room'), findsOneWidget);
    expect(find.text('This space · Quiet Room'), findsOneWidget);
    expect(find.text('All Spaces'), findsOneWidget);
    expect(find.text('Vote & Feedback'), findsOneWidget);
    expect(find.text('About'), findsOneWidget);
    expect(find.byKey(const Key('room_controls')), findsOneWidget);
    expect(find.text('Gathered in peace'), findsOneWidget);
    expect(find.text('Welcome'), findsOneWidget);
    expect(find.text('A quiet room.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('subnav_feed_tab')));
    await tester.pumpAndSettle();
    expect(openedFeed, isTrue);

    await _pumpDrawer(
      tester,
      onSelectSpaces: () => openedSpaces = true,
      onOpenVote: () => openedVote = true,
      onOpenAbout: () => openedAbout = true,
    );
    await tester.tap(find.byKey(const Key('subnav_spaces_tab')));
    await tester.pumpAndSettle();
    expect(openedSpaces, isTrue);

    await _pumpDrawer(tester, onOpenVote: () => openedVote = true);
    await tester.tap(find.byKey(const Key('open_feedback_and_voting_button')));
    await tester.pumpAndSettle();
    expect(openedVote, isTrue);

    await _pumpDrawer(tester, onOpenAbout: () => openedAbout = true);
    await tester.tap(find.byKey(const Key('large_font_drawer_about_button')));
    await tester.pumpAndSettle();
    expect(openedAbout, isTrue);
  });

  testWidgets('showVote false hides Vote & Feedback', (tester) async {
    await _pumpDrawer(tester, showVote: false);

    expect(find.text('Vote & Feedback'), findsNothing);
    expect(find.text('About'), findsOneWidget);
  });

  testWidgets('drawer tiles keep 48dp tap targets', (tester) async {
    await _pumpDrawer(tester);

    for (final key in <Key>[
      const Key('subnav_feed_tab'),
      const Key('subnav_spaces_tab'),
      const Key('open_feedback_and_voting_button'),
      const Key('large_font_drawer_about_button'),
    ]) {
      expect(tester.getSize(find.byKey(key)).height, greaterThanOrEqualTo(48));
    }
  });

  testWidgets('share thought button keeps Belong 1.0 copy and key', (tester) async {
    var pressed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          floatingActionButton: LargeFontShareThoughtButton(onPressed: () => pressed = true),
        ),
      ),
    );

    expect(find.byKey(const Key('large_font_share_thought_button')), findsOneWidget);
    expect(find.text('Share a thought'), findsOneWidget);
    expect(find.byTooltip('Share a thought'), findsOneWidget);
    await tester.tap(find.byKey(const Key('large_font_share_thought_button')));
    await tester.pump();
    expect(pressed, isTrue);
  });

  testWidgets('full-screen composer route keeps Belong 1.0 chrome', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showLargeFontComposer(
                context: context,
                composer: const SizedBox(key: Key('host_composer'), height: 80),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('large_font_composer_screen')), findsOneWidget);
    expect(find.byKey(const Key('large_font_composer_surface')), findsOneWidget);
    expect(find.byKey(const Key('host_composer')), findsOneWidget);
    expect(find.text('Share a thought'), findsOneWidget);
    expect(find.byTooltip('Close composer'), findsOneWidget);
    expect(tester.getSize(find.byTooltip('Close composer')).height, greaterThanOrEqualTo(48));

    await tester.tap(find.byTooltip('Close composer'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('large_font_composer_screen')), findsNothing);
  });

  testWidgets('image composer route uses the Belong 1.0 image title', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showLargeFontComposer(
                context: context,
                isImagePost: true,
                composer: const SizedBox.shrink(),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Share an image'), findsOneWidget);
  });
}

Future<void> _pumpDrawer(
  WidgetTester tester, {
  bool showVote = true,
  VoidCallback? onSelectFeed,
  VoidCallback? onSelectSpaces,
  VoidCallback? onOpenVote,
  VoidCallback? onOpenAbout,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        drawer: LargeFontHomeDrawer(
          spaceTitle: 'Quiet Room',
          feedSelected: true,
          spacesSelected: false,
          isContrast: false,
          primaryColor: const Color(0xFF2E6B56),
          showWelcome: true,
          welcomeTitle: 'Welcome',
          welcomeMessage: 'A quiet room.',
          gatheringSummary: 'Gathered in peace',
          showVote: showVote,
          spaceNavigation: const SizedBox(key: Key('room_controls'), height: 48),
          onSelectFeed: onSelectFeed ?? () {},
          onSelectSpaces: onSelectSpaces ?? () {},
          onOpenVote: onOpenVote ?? () {},
          onOpenAbout: onOpenAbout ?? () {},
        ),
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Scaffold.of(context).openDrawer(),
            child: const Text('Open menu'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open menu'));
  await tester.pumpAndSettle();
}
