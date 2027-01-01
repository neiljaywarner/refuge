import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_search_ui/refuge_search_ui.dart';

void main() {
  const item = CommunitySearchItem(
    id: 'post-1',
    authorName: 'Fellow Member',
    toneTag: '[Prayer Request]',
    content: 'Please pray for peace of mind this week.',
  );

  group('communitySearchMatchedTagLabel', () {
    test('returns null when query is empty', () {
      expect(communitySearchMatchedTagLabel(item: item, query: ''), isNull);
    });

    test('returns null when body text matches query', () {
      expect(communitySearchMatchedTagLabel(item: item, query: 'peace'), isNull);
    });

    test('returns null when author text matches query', () {
      expect(communitySearchMatchedTagLabel(item: item, query: 'fellow'), isNull);
    });

    test('returns tone tag label when only intent tag matches', () {
      expect(
        communitySearchMatchedTagLabel(item: item, query: 'prayer'),
        equals('Matched tag: Prayer Request'),
      );
    });

    test('returns special interest label when only tag field matches', () {
      const meme = CommunitySearchItem(
        id: 'post-2',
        authorName: 'Community Member',
        toneTag: '[Resource]',
        specialInterestTag: 'Christian Memes',
        content: 'Link to a calm video guide.',
      );
      expect(
        communitySearchMatchedTagLabel(item: meme, query: 'memes'),
        equals('Matched tag: Christian Memes'),
      );
    });

    test('strips only wrapping brackets from the tone tag', () {
      const unbracketed = CommunitySearchItem(
        id: 'post-3',
        authorName: 'Fellow Member',
        toneTag: 'Support',
        content: 'A quiet note.',
      );
      expect(
        communitySearchMatchedTagLabel(item: unbracketed, query: 'support'),
        equals('Matched tag: Support'),
      );
    });
  });

  group('communitySearchItemMatches', () {
    test('matches every item when query is empty or whitespace', () {
      expect(communitySearchItemMatches(item: item, query: ''), isTrue);
      expect(communitySearchItemMatches(item: item, query: '   '), isTrue);
    });

    test('matches body, author, tone tag, and special interest', () {
      const tagged = CommunitySearchItem(
        id: 'post-4',
        authorName: 'Fellow Member',
        toneTag: '[Resource]',
        specialInterestTag: 'Christian Memes',
        content: 'Link to a calm video guide.',
      );
      expect(communitySearchItemMatches(item: item, query: 'peace'), isTrue);
      expect(communitySearchItemMatches(item: item, query: 'FELLOW'), isTrue);
      expect(communitySearchItemMatches(item: item, query: 'prayer'), isTrue);
      expect(communitySearchItemMatches(item: tagged, query: 'memes'), isTrue);
    });

    test('returns false when no searchable field matches', () {
      expect(communitySearchItemMatches(item: item, query: 'xylophone'), isFalse);
    });
  });
}
