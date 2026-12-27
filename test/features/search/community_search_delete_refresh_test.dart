import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/branding/domain/community_brand_config.dart';
import 'package:refuge4serverpod/src/features/branding/presentation/brand_config_provider.dart';
import 'package:refuge4serverpod/src/features/profile/domain/member_profile.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/post.dart';
import 'package:refuge4serverpod/src/features/search/presentation/community_search_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _GuestProfile extends MemberProfileNotifier {
  @override
  MemberProfile build() => const MemberProfile.guest();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('search drops a reflection after a successful delete', (tester) async {
    final post = Post(
      id: 'search-own',
      authorName: 'Fellowship Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Delete this search result.',
      timestamp: DateTime.utc(2026, 1, 28),
      reactions: const {},
    );
    final repository = LocalPostRepository(isDevMode: false, initialPosts: [post]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          memberProfileProvider.overrideWith(_GuestProfile.new),
          communityBrandConfigProvider.overrideWithValue(const CommunityBrandConfig.belong()),
        ],
        child: MaterialApp(
          home: Scaffold(body: CommunitySearchView(repository: repository, isContrast: false)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Delete this search result.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('delete_own_reflection_button_search-own')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete_own_reflection_confirm_button')));
    await tester.pumpAndSettle();

    expect(repository.findPost(post.id), isNull);
    expect(find.text('Delete this search result.'), findsNothing);
  });
}
