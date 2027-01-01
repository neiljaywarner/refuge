import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_search_ui/refuge_search_ui.dart';

const _prayer = CommunitySearchItem(
  id: 'post-prayer',
  authorName: 'Fellow Member',
  toneTag: '[Prayer Request]',
  content: 'Please pray for peace of mind this week.',
);

const _meme = CommunitySearchItem(
  id: 'post-meme',
  authorName: 'Community Member',
  toneTag: '[Resource]',
  specialInterestTag: 'Christian Memes',
  content: 'Link to a calm video guide.',
);

void main() {
  test('SearchUiCopy keeps Belong 1.0 hint and empty-state defaults', () {
    const copy = SearchUiCopy();
    expect(copy.title, isEmpty);
    expect(
      copy.hintText,
      'Search posts, Memes, Online Resources / Videos, or special interests...',
    );
    expect(copy.emptyStateText, 'No matching community posts found.');
  });

  testWidgets('renders search field, Belong hint, and empty state by default', (tester) async {
    await _pumpSearch(tester, items: const []);

    expect(find.byKey(const Key('community_search_text_field')), findsOneWidget);
    expect(find.byIcon(Icons.search_rounded), findsOneWidget);
    expect(
      find.text('Search posts, Memes, Online Resources / Videos, or special interests...'),
      findsOneWidget,
    );
    expect(find.text('No matching community posts found.'), findsOneWidget);
    expect(find.byIcon(Icons.clear_rounded), findsNothing);
  });

  testWidgets('custom copy replaces title, hint, and empty-state text', (tester) async {
    await _pumpSearch(
      tester,
      items: const [],
      copy: const SearchUiCopy(
        title: 'Find posts',
        hintText: 'Search this group...',
        emptyStateText: 'Nothing matched.',
      ),
    );

    expect(find.text('Find posts'), findsOneWidget);
    expect(find.text('Search this group...'), findsOneWidget);
    expect(find.text('Nothing matched.'), findsOneWidget);
    expect(
      find.text('Search posts, Memes, Online Resources / Videos, or special interests...'),
      findsNothing,
    );
  });

  testWidgets('shows host result rows when the query is empty', (tester) async {
    await _pumpSearch(tester, items: const [_prayer, _meme]);

    expect(find.text('Please pray for peace of mind this week.'), findsOneWidget);
    expect(find.text('Link to a calm video guide.'), findsOneWidget);
    expect(find.text('No matching community posts found.'), findsNothing);
  });

  testWidgets('filters rows as the member types and shows a matched-tag chip', (tester) async {
    await _pumpSearch(tester, items: const [_prayer, _meme]);

    await tester.enterText(find.byKey(const Key('community_search_text_field')), 'prayer');
    await tester.pump();

    expect(find.text('Please pray for peace of mind this week.'), findsOneWidget);
    expect(find.text('Link to a calm video guide.'), findsNothing);
    expect(find.byKey(const Key('search_matched_tag_post-prayer')), findsOneWidget);
    expect(find.text('Matched tag: Prayer Request'), findsOneWidget);
    expect(find.byIcon(Icons.clear_rounded), findsOneWidget);
  });

  testWidgets('hides the matched-tag chip when body text already matches', (tester) async {
    await _pumpSearch(tester, items: const [_prayer]);

    await tester.enterText(find.byKey(const Key('community_search_text_field')), 'peace');
    await tester.pump();

    expect(find.text('Please pray for peace of mind this week.'), findsOneWidget);
    expect(find.byKey(const Key('search_matched_tag_post-prayer')), findsNothing);
  });

  testWidgets('clear button restores the unfiltered list', (tester) async {
    await _pumpSearch(tester, items: const [_prayer, _meme]);

    await tester.enterText(find.byKey(const Key('community_search_text_field')), 'memes');
    await tester.pump();
    expect(find.text('Please pray for peace of mind this week.'), findsNothing);
    expect(find.byKey(const Key('search_matched_tag_post-meme')), findsOneWidget);

    await tester.tap(find.byIcon(Icons.clear_rounded));
    await tester.pump();

    expect(find.text('Please pray for peace of mind this week.'), findsOneWidget);
    expect(find.text('Link to a calm video guide.'), findsOneWidget);
    expect(find.byIcon(Icons.clear_rounded), findsNothing);
  });

  testWidgets('whitespace-only query keeps the clear button hidden', (tester) async {
    await _pumpSearch(tester, items: const [_prayer]);

    await tester.enterText(find.byKey(const Key('community_search_text_field')), '   ');
    await tester.pump();

    expect(find.byIcon(Icons.clear_rounded), findsNothing);
    expect(find.text('Please pray for peace of mind this week.'), findsOneWidget);
  });

  testWidgets('unmatched query shows the empty-state copy', (tester) async {
    await _pumpSearch(tester, items: const [_prayer, _meme]);

    await tester.enterText(find.byKey(const Key('community_search_text_field')), 'xylophone');
    await tester.pump();

    expect(find.text('No matching community posts found.'), findsOneWidget);
    expect(find.text('Please pray for peace of mind this week.'), findsNothing);
  });
}

Future<void> _pumpSearch(
  WidgetTester tester, {
  required List<CommunitySearchItem> items,
  SearchUiCopy copy = const SearchUiCopy(),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: CommunitySearchView<CommunitySearchItem>(
          items: items,
          copy: copy,
          itemId: (item) => item.id,
          matchesQuery: (item, query) => communitySearchItemMatches(item: item, query: query),
          matchedTagLabel: (item, query) =>
              communitySearchMatchedTagLabel(item: item, query: query),
          itemBuilder: (context, item) => ListTile(title: Text(item.content)),
        ),
      ),
    ),
  );
  await tester.pump();
}
