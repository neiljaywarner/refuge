import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/bema_weekly/bema_weekly_study.dart';
import 'package:refuge4serverpod/src/features/branding/domain/community_brand_config.dart';
import 'package:refuge4serverpod/src/features/branding/presentation/brand_config_provider.dart';
import 'package:refuge4serverpod/src/features/reflections/data/post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/post.dart';
import 'package:refuge4serverpod/src/features/search/presentation/community_search_view.dart';

class _FakePostRepository extends Fake implements PostRepository {
  _FakePostRepository(this.posts);

  final List<Post> posts;

  @override
  Future<List<Post>> getPosts({required String spaceKey}) async =>
      posts.where((post) => post.spaceKey == spaceKey).toList();
}

Post _post(String id, String content, DateTime timestamp, {String space = 'prayer'}) => Post(
  id: id,
  authorName: 'Fellow Member',
  spaceKey: space,
  toneTag: '[Prayer Request]',
  content: content,
  timestamp: timestamp,
  reactions: const {},
);

final _posts = <Post>[
  _post('old-test', 'A quiet note before the pause check.', DateTime.utc(2026, 10, 25)),
  _post('other-room', 'Hello from the memes room.', DateTime.utc(2026, 11, 28), space: 'memes'),
  _post('bema-prayer', 'Praying for the group this Sunday.', DateTime.utc(2026, 11, 28)),
];

Future<void> _pumpSearch(WidgetTester tester, CommunityBrandConfig brand) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [communityBrandConfigProvider.overrideWithValue(brand)],
      child: MaterialApp(
        home: Scaffold(
          body: CommunitySearchView(repository: _FakePostRepository(_posts), isContrast: false),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('the bema feed skips rows from before the demo started', () {
    expect(bemaKeepsFeedPost(_posts[0]), isFalse);
    expect(bemaKeepsFeedPost(_posts[1]), isFalse);
    expect(bemaKeepsFeedPost(_posts[2]), isTrue);
  });

  test('a real prayer that says belong is kept', () {
    expect(
      bemaKeepsFeedPost(
        _post('belong-here', 'I feel like I belong here this Sunday.', DateTime.utc(2026, 11, 28)),
      ),
      isTrue,
    );
  });

  testWidgets('bema search shows only what the bema feed shows', (tester) async {
    await _pumpSearch(tester, const CommunityBrandConfig.bema());

    expect(find.textContaining('Praying for the group'), findsOneWidget);
    expect(find.textContaining('pause check'), findsNothing);
    expect(find.textContaining('memes room'), findsNothing);
    expect(find.text('Search posts in this group...'), findsOneWidget);
  });

  testWidgets('other brands still search every room', (tester) async {
    await _pumpSearch(tester, const CommunityBrandConfig.belong());

    expect(find.textContaining('Praying for the group'), findsOneWidget);
    expect(find.textContaining('pause check'), findsOneWidget);
    expect(find.textContaining('memes room'), findsOneWidget);
  });
}
