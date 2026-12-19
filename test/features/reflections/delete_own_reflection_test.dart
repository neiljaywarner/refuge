import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/profile/domain/member_profile.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/post.dart';
import 'package:refuge4serverpod/src/features/reflections/presentation/delete_own_reflection_dialog.dart';
import 'package:refuge4serverpod/src/features/reflections/presentation/reflection_card.dart';

void main() {
  group('isOwnReflection', () {
    test('matches a signed-in author id', () {
      expect(
        isOwnReflection(
          postAuthorId: 'member-1',
          postAuthorName: 'Fellow Member',
          isSignedIn: true,
          currentUserId: 'member-1',
          currentDisplayName: 'Fellow Member',
        ),
        isTrue,
      );
    });

    test('does not match another signed-in author', () {
      expect(
        isOwnReflection(
          postAuthorId: 'member-2',
          postAuthorName: 'Fellow Member',
          isSignedIn: true,
          currentUserId: 'member-1',
          currentDisplayName: 'Fellow Member',
        ),
        isFalse,
      );
    });

    test('matches a guest post by display name', () {
      expect(
        isOwnReflection(
          postAuthorId: null,
          postAuthorName: 'Fellowship Member',
          isSignedIn: false,
          currentUserId: 'guest',
          currentDisplayName: 'Fellowship Member',
        ),
        isTrue,
      );
    });
  });

  testWidgets('delete dialog cancel keeps the reflection', (tester) async {
    var confirmed = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                confirmed = await DeleteOwnReflectionDialog.show(context);
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsIdentifier('delete_own_reflection_dialog'),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const Key('delete_own_reflection_cancel_button')),
    );
    await tester.pumpAndSettle();
    expect(confirmed, isFalse);
  });

  testWidgets('own guest reflection shows delete and removes the post', (
    tester,
  ) async {
    final repository = LocalPostRepository(
      initialPosts: [
        Post(
          id: 'own-1',
          authorName: 'Fellowship Member',
          spaceKey: 'prayer',
          toneTag: 'Gentle',
          content: 'A quiet guest reflection.',
          timestamp: DateTime.utc(2026, 1, 1),
          reactions: const {},
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          postRepositoryProvider.overrideWithValue(repository),
          memberProfileProvider.overrideWith(_GuestProfile.new),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ReflectionCard(
              post: (await repository.getPosts(spaceKey: 'prayer')).single,
              isContrast: false,
              onAddReaction: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.bySemanticsIdentifier('delete_own_reflection_button'),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const Key('delete_own_reflection_button_own-1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('delete_own_reflection_confirm_button')),
    );
    await tester.pumpAndSettle();

    expect(await repository.getPosts(spaceKey: 'prayer'), isEmpty);
  });

  test('local repository deletePost removes one reflection', () async {
    final repository = LocalPostRepository(
      initialPosts: [
        Post(
          id: 'keep-1',
          authorName: 'David M.',
          spaceKey: 'prayer',
          toneTag: 'Gentle',
          content: 'Keep this.',
          timestamp: DateTime.utc(2026, 1, 1),
          reactions: const {},
        ),
        Post(
          id: 'drop-1',
          authorName: 'Fellowship Member',
          spaceKey: 'prayer',
          toneTag: 'Gentle',
          content: 'Remove this.',
          timestamp: DateTime.utc(2026, 1, 2),
          reactions: const {},
        ),
      ],
    );

    await repository.deletePost(postId: 'drop-1');
    final remaining = await repository.getPosts(spaceKey: 'prayer');
    expect(remaining.map((post) => post.id), ['keep-1']);
  });
}

class _GuestProfile extends MemberProfileNotifier {
  @override
  MemberProfile build() => const MemberProfile.guest();
}
