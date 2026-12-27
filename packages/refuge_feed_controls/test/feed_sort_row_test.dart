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

  testWidgets('isContrast true builds with the same keys', (tester) async {
    await _pumpSortRow(tester, onSelectSort: (_) {}, isContrast: true);

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('feed_sort_popup_button')), findsOneWidget);
    for (final option in FeedSortOption.values) {
      expect(find.byKey(Key('feed_sort_chip_${option.name}')), findsOneWidget);
    }
    expect(find.text('Sort: '), findsOneWidget);
  });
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
