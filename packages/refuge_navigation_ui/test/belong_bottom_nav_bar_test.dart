import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_navigation_ui/refuge_navigation_ui.dart';

void main() {
  test('BelongBottomTab keeps Belong 1.0 labels, icons, and semantics ids', () {
    expect(BelongBottomTab.values.map((tab) => tab.name).toList(), [
      'home',
      'notifications',
      'msgs',
      'search',
    ]);
    expect(BelongBottomTab.home.label, 'Home');
    expect(BelongBottomTab.notifications.label, 'Notifications');
    expect(BelongBottomTab.msgs.label, 'Messages');
    expect(BelongBottomTab.search.label, 'Search');
    expect(BelongBottomTab.home.icon, Icons.home_rounded);
    expect(BelongBottomTab.notifications.icon, Icons.notifications_none_rounded);
    expect(BelongBottomTab.msgs.icon, Icons.chat_bubble_outline_rounded);
    expect(BelongBottomTab.search.icon, Icons.search_rounded);
    expect(BelongBottomTab.msgs.semanticsIdentifier, 'bottom_nav_tab_messages');
    expect(BelongBottomTab.home.semanticsIdentifier, 'bottom_nav_tab_home');
    expect(belongBottomNavDestinations.map((destination) => destination.id).toList(), [
      'home',
      'notifications',
      'msgs',
      'search',
    ]);
  });

  testWidgets('renders all 4 navigation labels and icons at the same time', (tester) async {
    BelongBottomTab selectedTab = BelongBottomTab.home;
    await _pumpNavBar(tester, currentTab: selectedTab, onSelectTab: (tab) => selectedTab = tab);

    expect(find.byKey(const Key('belong_bottom_nav_bar')), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('Messages'), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
    expect(find.byIcon(Icons.home_rounded), findsOneWidget);
    expect(find.byIcon(Icons.notifications_none_rounded), findsOneWidget);
    expect(find.byIcon(Icons.chat_bubble_outline_rounded), findsOneWidget);
    expect(find.byIcon(Icons.search_rounded), findsOneWidget);

    await tester.tap(find.text('Messages'));
    await tester.pump();
    expect(selectedTab, BelongBottomTab.msgs);

    await tester.tap(find.text('Search'));
    await tester.pump();
    expect(selectedTab, BelongBottomTab.search);
  });

  testWidgets('high contrast mode keeps labels and uses yellow active chrome', (tester) async {
    await _pumpNavBar(
      tester,
      currentTab: BelongBottomTab.notifications,
      isContrast: true,
      theme: ThemeData.dark(),
    );

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('Messages'), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
    expect(find.byKey(const Key('bottom_nav_label_notifications')), findsOneWidget);

    final bar = tester.widget<DecoratedBox>(find.byKey(const Key('belong_bottom_nav_bar')));
    final decoration = bar.decoration as BoxDecoration;
    expect(decoration.color, Colors.black);
    expect((decoration.border! as Border).top.color, Colors.yellow);
    expect((decoration.border! as Border).top.width, 2.0);

    final activeLabel = tester.widget<Text>(
      find.byKey(const Key('bottom_nav_label_notifications')),
    );
    expect(activeLabel.style?.color, Colors.yellow);
    expect(activeLabel.style?.fontWeight, FontWeight.bold);
  });

  testWidgets('unread count badge appears on Notifications when count > 0', (tester) async {
    await _pumpNavBar(tester, unreadNotificationsCount: 5);

    expect(find.byKey(const Key('bottom_nav_notifications_badge')), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
  });

  testWidgets('unread count badge stays hidden when count is 0', (tester) async {
    await _pumpNavBar(tester);

    expect(find.byKey(const Key('bottom_nav_notifications_badge')), findsNothing);
  });

  testWidgets('does not overflow on a 320px-wide compact screen', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await _pumpNavBar(tester, currentTab: BelongBottomTab.msgs, unreadNotificationsCount: 12);

    expect(tester.takeException(), isNull);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('Messages'), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
    expect(find.byKey(const Key('bottom_nav_notifications_badge')), findsOneWidget);
  });

  testWidgets('labels stay on one line and each tab is at least 48dp tall', (tester) async {
    await _pumpNavBar(tester, textScale: 2);

    for (final tab in BelongBottomTab.values) {
      final label = tester.widget<Text>(find.byKey(Key('bottom_nav_label_${tab.name}')));
      expect(label.maxLines, 1);
      expect(label.softWrap, isFalse);
      expect(label.overflow, TextOverflow.ellipsis);
      expect(find.byTooltip(tab.label), findsWidgets);

      final size = tester.getSize(find.byKey(Key('bottom_nav_tab_${tab.name}')));
      expect(size.height, greaterThanOrEqualTo(48));
    }
  });

  testWidgets('selected tab reports selected button semantics', (tester) async {
    final handle = tester.ensureSemantics();
    await _pumpNavBar(tester, currentTab: BelongBottomTab.home);

    expect(find.bySemanticsIdentifier('bottom_nav_tab_home'), findsOneWidget);
    expect(find.bySemanticsIdentifier('bottom_nav_tab_messages'), findsOneWidget);

    final selected = tester.getSemantics(find.bySemanticsIdentifier('bottom_nav_tab_home'));
    expect(selected.flagsCollection.isSelected, Tristate.isTrue);
    expect(selected.flagsCollection.isButton, isTrue);
    expect(selected.label, contains('Home tab, active'));

    final unselected = tester.getSemantics(find.bySemanticsIdentifier('bottom_nav_tab_search'));
    expect(unselected.flagsCollection.isSelected, isNot(Tristate.isTrue));
    expect(unselected.label, contains('Search tab'));
    handle.dispose();
  });

  testWidgets('custom destinations keep the same bar chrome and tap targets', (tester) async {
    String? selectedId;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: RefugeBottomNavBar(
            destinations: const [
              RefugeNavDestination(
                id: 'home',
                label: 'Home',
                icon: Icons.home_rounded,
                semanticsIdentifier: 'bottom_nav_tab_home',
              ),
              RefugeNavDestination(
                id: 'inbox',
                label: 'Inbox',
                icon: Icons.notifications_none_rounded,
                semanticsIdentifier: 'bottom_nav_tab_inbox',
                showsUnreadBadge: true,
              ),
            ],
            currentDestinationId: 'home',
            onSelectDestination: (id) => selectedId = id,
            isContrast: false,
            unreadCount: 3,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Inbox'), findsOneWidget);
    expect(find.byKey(const Key('bottom_nav_notifications_badge')), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    await tester.tap(find.byKey(const Key('bottom_nav_tab_inbox')));
    await tester.pump();
    expect(selectedId, 'inbox');
  });

  testWidgets('custom destination ids outside BelongBottomTab can select and receive taps', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    String? selectedId;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: RefugeBottomNavBar(
            destinations: const [
              RefugeNavDestination(
                id: 'home',
                label: 'Home',
                icon: Icons.home_rounded,
                semanticsIdentifier: 'bottom_nav_tab_home',
              ),
              RefugeNavDestination(
                id: 'events',
                label: 'Events',
                icon: Icons.event_outlined,
                semanticsIdentifier: 'bottom_nav_tab_events',
              ),
            ],
            currentDestinationId: 'events',
            onSelectDestination: (id) => selectedId = id,
            isContrast: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('bottom_nav_tab_events')), findsOneWidget);
    final selected = tester.getSemantics(find.bySemanticsIdentifier('bottom_nav_tab_events'));
    expect(selected.flagsCollection.isSelected, Tristate.isTrue);
    expect(selected.label, contains('Events tab, active'));

    await tester.tap(find.byKey(const Key('bottom_nav_tab_events')));
    await tester.pump();
    expect(selectedId, 'events');
    handle.dispose();
  });

  testWidgets('Belong 1.0 four tabs stay equal-width on a 360dp bar', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await _pumpNavBar(tester);

    final widths = [
      for (final tab in BelongBottomTab.values)
        tester.getSize(find.byKey(Key('bottom_nav_tab_${tab.name}'))).width,
    ];
    expect(widths, everyElement(closeTo(90, 0.5)));
    expect(find.byType(SingleChildScrollView), findsNothing);
  });

  testWidgets('narrow bar keeps each custom destination at least 48dp wide', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final destinations = [
      for (var i = 0; i < 8; i++)
        RefugeNavDestination(
          id: 'tab_$i',
          label: 'Tab $i',
          icon: Icons.circle_outlined,
          semanticsIdentifier: 'bottom_nav_tab_custom_$i',
        ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: RefugeBottomNavBar(
            destinations: destinations,
            currentDestinationId: 'tab_0',
            onSelectDestination: (_) {},
            isContrast: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SingleChildScrollView), findsOneWidget);
    for (var i = 0; i < 8; i++) {
      final size = tester.getSize(find.byKey(Key('bottom_nav_tab_tab_$i')));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    }
  });
}

Future<void> _pumpNavBar(
  WidgetTester tester, {
  BelongBottomTab currentTab = BelongBottomTab.home,
  ValueChanged<BelongBottomTab>? onSelectTab,
  bool isContrast = false,
  int unreadNotificationsCount = 0,
  ThemeData? theme,
  double textScale = 1,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme:
          theme ?? ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2E6B56))),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        bottomNavigationBar: BelongBottomNavBar(
          currentTab: currentTab,
          isContrast: isContrast,
          unreadNotificationsCount: unreadNotificationsCount,
          onSelectTab: onSelectTab ?? (_) {},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
