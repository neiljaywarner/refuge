import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_spaces_ui/refuge_spaces_ui.dart';

const _genericCopy = SpacesUiCopy(
  directoryHeader: 'Community Spaces',
  directorySubtitle: 'Pick a room and join at your own pace.',
  emptyStateTitle: 'No spaces listed yet',
  emptyStateBody: 'Check back later for community rooms.',
  comingSoonLabel: 'Soon',
  pendingLabel: 'Later',
);

const _genericSections = [
  SpaceSection(
    heading: 'PINNED',
    items: [
      SpaceItem(
        slug: 'welcome',
        title: 'Welcome Room',
        emoji: '👋',
        subtitle: 'Say hello at your own pace',
      ),
    ],
  ),
  SpaceSection(
    heading: 'COMMUNITY',
    items: [
      SpaceItem(
        slug: 'general',
        title: 'General Chat',
        emoji: '💬',
        subtitle: 'Everyday community conversation',
      ),
      SpaceItem(
        slug: 'events',
        title: 'Community Events',
        emoji: '🗓️',
        subtitle: 'Upcoming sensory-friendly meetups',
        isComingSoon: true,
      ),
    ],
  ),
  SpaceSection(
    heading: 'LINKS',
    items: [
      SpaceItem(
        slug: 'guidelines',
        title: 'Community Guidelines',
        emoji: '📜',
        subtitle: 'Shared kindness commitments',
        isComingSoon: true,
        isPending: true,
      ),
      SpaceItem(
        slug: 'partner_site',
        title: 'Partner Site',
        emoji: '🔗',
        subtitle: 'Visit example.com',
        externalUrl: 'https://example.com',
      ),
      SpaceItem(
        slug: 'android_app',
        title: 'Download the Android App',
        emoji: '🤖',
        subtitle: 'Install steps for this device',
        installFocus: SpaceInstallFocus.android,
      ),
    ],
  ),
];

void main() {
  testWidgets('default copy hides header chrome and renders grouped rows', (tester) async {
    await _pumpDirectory(tester, sections: _genericSections);

    expect(find.byKey(const Key('belong_spaces_directory_list')), findsOneWidget);
    expect(find.text('Community Spaces'), findsNothing);
    expect(find.byKey(const Key('spaces_directory_empty_state')), findsNothing);
    expect(find.text('PINNED'), findsOneWidget);
    expect(find.text('COMMUNITY'), findsOneWidget);
    expect(find.text('LINKS'), findsOneWidget);
    expect(find.text('General Chat'), findsOneWidget);
    expect(find.text('Coming Soon'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.byIcon(Icons.open_in_new_rounded), findsOneWidget);
    expect(find.byIcon(Icons.menu_book_outlined), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right_rounded), findsWidgets);
  });

  testWidgets('custom copy replaces header, subtitle, empty state, and badges', (tester) async {
    await _pumpDirectory(tester, sections: const [], copy: _genericCopy);

    expect(find.text('Community Spaces'), findsOneWidget);
    expect(find.text('Pick a room and join at your own pace.'), findsOneWidget);
    expect(find.byKey(const Key('spaces_directory_empty_state')), findsOneWidget);
    expect(find.text('No spaces listed yet'), findsOneWidget);
    expect(find.text('Check back later for community rooms.'), findsOneWidget);

    await _pumpDirectory(tester, sections: _genericSections, copy: _genericCopy);
    expect(find.text('Soon'), findsOneWidget);
    expect(find.text('Later'), findsOneWidget);
    expect(find.text('Coming Soon'), findsNothing);
    expect(find.text('Pending'), findsNothing);
  });

  testWidgets('tapping a room reports that space', (tester) async {
    SpaceItem? selected;
    await _pumpDirectory(
      tester,
      sections: _genericSections,
      onSelectSpaceItem: (item) => selected = item,
    );

    await tester.tap(find.text('General Chat'));
    await tester.pump();

    expect(selected?.slug, 'general');
  });

  testWidgets('external links and install guides use their callbacks', (tester) async {
    SpaceItem? openedLink;
    SpaceItem? openedGuide;
    SpaceItem? selected;
    await _pumpDirectory(
      tester,
      sections: _genericSections,
      onSelectSpaceItem: (item) => selected = item,
      onOpenExternalLink: (item) => openedLink = item,
      onOpenInstallGuide: (item) => openedGuide = item,
    );

    await tester.ensureVisible(find.text('Partner Site'));
    await tester.tap(find.text('Partner Site'));
    await tester.pump();
    expect(openedLink?.slug, 'partner_site');
    expect(selected, isNull);

    await tester.ensureVisible(find.text('Download the Android App'));
    await tester.tap(find.text('Download the Android App'));
    await tester.pump();
    expect(openedGuide?.slug, 'android_app');
    expect(selected, isNull);
  });

  testWidgets('pinned rows stay unselected and community rows report selection', (tester) async {
    final handle = tester.ensureSemantics();
    await _pumpDirectory(tester, sections: _genericSections, selectedSpaceSlug: 'welcome');

    final pinned = tester.getSemantics(find.byKey(const Key('space_tile_welcome')));
    expect(pinned.flagsCollection.isSelected, isNot(Tristate.isTrue));

    await _pumpDirectory(tester, sections: _genericSections, selectedSpaceSlug: 'general');
    final selected = tester.getSemantics(find.byKey(const Key('space_tile_general')));
    expect(selected.flagsCollection.isSelected, Tristate.isTrue);
    expect(selected.flagsCollection.isButton, isTrue);
    handle.dispose();
  });

  testWidgets('muted notifications tile appears and fires its tap callback', (tester) async {
    var tapped = false;
    await _pumpDirectory(
      tester,
      sections: _genericSections,
      showMutedNotificationsTile: true,
      onMutedNotificationsTap: () => tapped = true,
    );

    expect(find.byKey(const Key('notifications_muted_spaces_tile')), findsOneWidget);
    expect(find.text('Notifications muted in system settings'), findsOneWidget);
    expect(find.text('Tap to adjust calm digest schedules or re-enable later'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('notifications_muted_spaces_tile')));
    await tester.tap(find.byKey(const Key('notifications_muted_spaces_tile')));
    await tester.pump();
    expect(tapped, isTrue);
  });

  testWidgets('space tiles keep a 48dp minimum height', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpDirectory(tester, sections: _genericSections);
    final tile = find.byKey(const Key('space_tile_partner_site'));
    await tester.ensureVisible(tile);
    await tester.pump();
    expect(tester.getRect(tile).height, greaterThanOrEqualTo(48));
  });
}

Future<void> _pumpDirectory(
  WidgetTester tester, {
  required List<SpaceSection> sections,
  SpacesUiCopy copy = const SpacesUiCopy(),
  String selectedSpaceSlug = 'general',
  ValueChanged<SpaceItem>? onSelectSpaceItem,
  ValueChanged<SpaceItem>? onOpenExternalLink,
  ValueChanged<SpaceItem>? onOpenInstallGuide,
  bool showMutedNotificationsTile = false,
  VoidCallback? onMutedNotificationsTap,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(800, 2400);
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SpacesDirectoryView(
          sections: sections,
          selectedSpaceSlug: selectedSpaceSlug,
          onSelectSpaceItem: onSelectSpaceItem ?? (_) {},
          onOpenExternalLink: onOpenExternalLink,
          onOpenInstallGuide: onOpenInstallGuide,
          showMutedNotificationsTile: showMutedNotificationsTile,
          onMutedNotificationsTap: onMutedNotificationsTap,
          copy: copy,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
