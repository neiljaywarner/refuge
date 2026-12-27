import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_feed_controls/refuge_feed_controls.dart';

void main() {
  test('FeedSortOption values keep Belong 1.0 labels, emoji, and descriptions', () {
    expect(FeedSortOption.values.map((option) => option.name).toList(), [
      'latest',
      'forYou',
      'newActivity',
      'oldest',
      'popular',
      'likes',
      'alphabetical',
    ]);
    expect(FeedSortOption.latest.label, 'Latest');
    expect(FeedSortOption.latest.emoji, '🕒');
    expect(FeedSortOption.latest.description, 'Newest reflections first');
    expect(FeedSortOption.forYou.label, 'For you');
    expect(FeedSortOption.forYou.emoji, '✨');
    expect(FeedSortOption.forYou.description, 'Curated for your interests & unhurried care');
    expect(FeedSortOption.newActivity.label, 'New Activity');
    expect(FeedSortOption.newActivity.emoji, '💬');
    expect(FeedSortOption.newActivity.description, 'Recent discussion replies floating to top');
    expect(FeedSortOption.oldest.label, 'Oldest');
    expect(FeedSortOption.oldest.emoji, '📜');
    expect(FeedSortOption.oldest.description, 'Chronological earliest reflections first');
    expect(FeedSortOption.popular.label, 'Popular');
    expect(FeedSortOption.popular.emoji, '🔥');
    expect(FeedSortOption.popular.description, 'Most engaged reflections & discussions');
    expect(FeedSortOption.likes.label, 'Likes');
    expect(FeedSortOption.likes.emoji, '❤️');
    expect(FeedSortOption.likes.description, 'Highest care affirmations & qualitative reactions');
    expect(FeedSortOption.alphabetical.label, 'Alphabetical');
    expect(FeedSortOption.alphabetical.emoji, '🔤');
    expect(FeedSortOption.alphabetical.description, 'Alphabetical A-Z by reflection text');
  });

  testWidgets('renders every sort option chip and the popup button', (tester) async {
    await _pumpSortRow(tester, onSelectSort: (_) {});

    expect(find.byKey(const Key('feed_sort_popup_button')), findsOneWidget);
    for (final option in FeedSortOption.values) {
      expect(find.byKey(Key('feed_sort_chip_${option.name}')), findsOneWidget);
    }
  });

  testWidgets('tapping a chip fires onSelectSort with that option', (tester) async {
    FeedSortOption? selected;
    await _pumpSortRow(tester, onSelectSort: (option) => selected = option);

    await tester.ensureVisible(find.byKey(const Key('feed_sort_chip_oldest')));
    await tester.tap(find.byKey(const Key('feed_sort_chip_oldest')));
    await tester.pumpAndSettle();

    expect(selected, FeedSortOption.oldest);
  });

  testWidgets('tapping a popup item fires onSelectSort with that option', (tester) async {
    FeedSortOption? selected;
    await _pumpSortRow(tester, onSelectSort: (option) => selected = option);

    await tester.tap(find.byKey(const Key('feed_sort_popup_button')));
    await tester.pumpAndSettle();
    for (final option in FeedSortOption.values) {
      expect(find.byKey(Key('feed_sort_menu_item_${option.name}')), findsOneWidget);
    }
    await tester.tap(find.byKey(const Key('feed_sort_menu_item_popular')));
    await tester.pumpAndSettle();

    expect(selected, FeedSortOption.popular);
  });

  testWidgets('selected chip reports selected semantics', (tester) async {
    final handle = tester.ensureSemantics();
    await _pumpSortRow(tester, onSelectSort: (_) {});

    final selected = tester.getSemantics(find.byKey(const Key('feed_sort_chip_latest')));
    expect(selected.flagsCollection.isSelected, Tristate.isTrue);
    expect(selected.flagsCollection.isButton, isTrue);

    final unselected = tester.getSemantics(find.byKey(const Key('feed_sort_chip_oldest')));
    expect(unselected.flagsCollection.isSelected, isNot(Tristate.isTrue));
    handle.dispose();
  });

  testWidgets('popup, chips, and menu items expose semantics identifiers', (tester) async {
    final handle = tester.ensureSemantics();
    await _pumpSortRow(tester, onSelectSort: (_) {});

    expect(find.bySemanticsIdentifier('feed_sort_popup_button'), findsOneWidget);
    for (final option in FeedSortOption.values) {
      expect(find.bySemanticsIdentifier('feed_sort_chip_${option.name}'), findsOneWidget);
    }

    await tester.tap(find.byKey(const Key('feed_sort_popup_button')));
    await tester.pumpAndSettle();
    for (final option in FeedSortOption.values) {
      expect(find.bySemanticsIdentifier('feed_sort_menu_item_${option.name}'), findsOneWidget);
    }
    handle.dispose();
  });

  testWidgets('isContrast true builds with the same keys', (tester) async {
    await _pumpSortRow(tester, onSelectSort: (_) {}, isContrast: true);

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('feed_sort_popup_button')), findsOneWidget);
    for (final option in FeedSortOption.values) {
      expect(find.byKey(Key('feed_sort_chip_${option.name}')), findsOneWidget);
    }
    expect(find.text('Sort: '), findsOneWidget);
  });

  testWidgets('isContrast true uses black fill, white borders, and yellow popup chrome', (
    tester,
  ) async {
    await _pumpSortRow(tester, onSelectSort: (_) {}, isContrast: true);

    final decoration = _popupControlDecoration(tester);
    expect(decoration.color, Colors.black);
    expect(_borderColor(decoration), Colors.white);
    expect(_popupIcon(tester).color, Colors.yellow);
    expect(tester.widget<Text>(find.text('Sort: ')).style?.color, Colors.yellow);
    expect(_popupMenuBorderColor(tester), Colors.white);
  });

  testWidgets('isContrast false uses theme primary chrome and divider popup border', (
    tester,
  ) async {
    await _pumpSortRow(tester, onSelectSort: (_) {});

    final theme = Theme.of(tester.element(find.byType(FeedSortRow)));
    final decoration = _popupControlDecoration(tester);
    expect(decoration.color, theme.colorScheme.primary.withValues(alpha: 0.08));
    expect(_borderColor(decoration), theme.colorScheme.primary.withValues(alpha: 0.2));
    expect(_popupIcon(tester).color, theme.colorScheme.primary);
    expect(tester.widget<Text>(find.text('Sort: ')).style?.color, theme.colorScheme.primary);
    expect(_popupMenuBorderColor(tester), theme.dividerColor);
  });
}

BoxDecoration _popupControlDecoration(WidgetTester tester) {
  final container = tester.widget<Container>(
    find.descendant(
      of: find.byKey(const Key('feed_sort_popup_button')),
      matching: find.byType(Container),
    ),
  );
  return container.decoration! as BoxDecoration;
}

Color _borderColor(BoxDecoration decoration) => (decoration.border! as Border).top.color;

Icon _popupIcon(WidgetTester tester) => tester.widget<Icon>(
  find.descendant(
    of: find.byKey(const Key('feed_sort_popup_button')),
    matching: find.byIcon(Icons.sort_rounded),
  ),
);

Color _popupMenuBorderColor(WidgetTester tester) {
  final button = tester.widget<PopupMenuButton<FeedSortOption>>(
    find.byKey(const Key('feed_sort_popup_button')),
  );
  return (button.shape! as RoundedRectangleBorder).side.color;
}

Future<void> _pumpSortRow(
  WidgetTester tester, {
  required ValueChanged<FeedSortOption> onSelectSort,
  bool isContrast = false,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(1600, 800);
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: FeedSortRow(
          activeSort: FeedSortOption.latest,
          onSelectSort: onSelectSort,
          isContrast: isContrast,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
