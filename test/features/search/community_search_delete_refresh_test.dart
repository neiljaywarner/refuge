import 'dart:async';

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

  testWidgets('search ignores a second delete tap while the first is pending', (tester) async {
    final post = Post(
      id: 'search-overlap',
      authorName: 'Fellowship Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Delete this search result once.',
      timestamp: DateTime.utc(2026, 1, 28),
      reactions: const {},
    );
    final repository = _GatedDeleteRepository(initialPosts: [post]);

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

    await tester.tap(find.byKey(const Key('delete_own_reflection_button_search-overlap')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete_own_reflection_confirm_button')));
    await tester.pump();
    await repository.started.future;
    await tester.pumpAndSettle();

    expect(find.text('Delete this search result once.'), findsOneWidget);
    expect(find.text('Delete this reflection?'), findsNothing);
    await tester.tap(find.byKey(const Key('delete_own_reflection_button_search-overlap')));
    await tester.pump();
    expect(find.text('Delete this reflection?'), findsNothing);
    expect(repository.calls, 1);

    repository.release();
    await tester.pumpAndSettle();
    expect(find.text('Delete this search result once.'), findsNothing);
  });

  testWidgets('search drops a deleted reflection after the card unmounts', (tester) async {
    final post = Post(
      id: 'search-unmount',
      authorName: 'Fellowship Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Delete this search result after unmount.',
      timestamp: DateTime.utc(2026, 1, 28),
      reactions: const {},
    );
    final repository = _GatedDeleteRepository(initialPosts: [post]);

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

    await tester.tap(find.byKey(const Key('delete_own_reflection_button_search-unmount')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete_own_reflection_confirm_button')));
    await tester.pump();
    await repository.started.future;

    await tester.enterText(find.byKey(const Key('community_search_text_field')), 'no-such-match');
    await tester.pumpAndSettle();
    expect(find.text('Delete this search result after unmount.'), findsNothing);

    repository.release();
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.clear_rounded));
    await tester.pumpAndSettle();

    expect(repository.findPost(post.id), isNull);
    expect(find.text('Delete this search result after unmount.'), findsNothing);
  });
}

class _GatedDeleteRepository extends LocalPostRepository {
  _GatedDeleteRepository({super.initialPosts});

  final started = Completer<void>();
  final _gate = Completer<void>();
  var calls = 0;

  void release() {
    if (!_gate.isCompleted) _gate.complete();
  }

  @override
  Future<void> deletePost({required String postId}) async {
    calls++;
    if (!started.isCompleted) started.complete();
    await _gate.future;
    await super.deletePost(postId: postId);
  }
}
