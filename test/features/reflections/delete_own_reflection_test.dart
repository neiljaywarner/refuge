import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/profile/domain/member_profile.dart';
import 'package:refuge4serverpod/src/features/reflections/data/appwrite_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/pending_post_outbox.dart';
import 'package:refuge4serverpod/src/features/reflections/data/post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/post.dart';
import 'package:refuge4serverpod/src/features/reflections/presentation/delete_own_reflection_dialog.dart';
import 'package:refuge4serverpod/src/features/reflections/presentation/reflection_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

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
    expect(find.bySemanticsIdentifier('delete_own_reflection_dialog'), findsOneWidget);
    await tester.tap(find.byKey(const Key('delete_own_reflection_cancel_button')));
    await tester.pumpAndSettle();
    expect(confirmed, isFalse);
  });

  testWidgets('own guest reflection shows delete and removes the post', (tester) async {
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

    expect(find.bySemanticsIdentifier('delete_own_reflection_button'), findsOneWidget);
    await tester.tap(find.byKey(const Key('delete_own_reflection_button_own-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete_own_reflection_confirm_button')));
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

  test('deletePost clears a saved snapshot so restart does not restore it', () async {
    final post = Post(
      id: 'saved-own',
      authorName: 'Fellowship Member',
      spaceKey: 'prayer',
      toneTag: 'Gentle',
      content: 'Keep this private until delete.',
      timestamp: DateTime.utc(2026, 1, 3),
      reactions: const {},
    );
    final repository = LocalPostRepository(initialPosts: [post]);
    await repository.toggleSavePost(postId: 'saved-own');
    expect(await repository.getSavedPosts(), isNotEmpty);

    await repository.deletePost(postId: 'saved-own');
    expect(await repository.getSavedPosts(), isEmpty);

    final restarted = LocalPostRepository(initialPosts: []);
    expect(await restarted.getSavedPosts(), isEmpty);
  });

  test('cloud delete removes the Firestore document and pending outbox row', () async {
    final fs = FakeFirebaseFirestore();
    await fs.collection('reflections_dev').doc('cloud-own').set({
      'authorName': 'Fellow Member',
      'spaceKey': 'prayer',
      'content': 'Cloud reflection.',
      'createdAt': '2026-11-10T03:00:00.000Z',
      'toneTag': '[Support]',
      'reactions': {'relatable': 0},
    });
    final fallback = LocalPostRepository(
      isDevMode: false,
      initialPosts: [
        Post(
          id: 'cloud-own',
          authorName: 'Fellow Member',
          spaceKey: 'prayer',
          toneTag: '[Support]',
          content: 'Cloud reflection.',
          timestamp: DateTime.utc(2026, 11, 10, 3),
          reactions: const {},
        ),
      ],
    );
    final outbox = PendingPostOutbox(environment: 'dev', memory: {});
    final repository = AppwritePostRepository(
      isDevMode: true,
      customFirestore: fs,
      fallback: fallback,
      outbox: outbox,
    );

    await repository.deletePost(postId: 'cloud-own');

    expect(fallback.findPost('cloud-own'), isNull);
    expect(await outbox.ids(), isEmpty);
    expect((await fs.collection('reflections_dev').doc('cloud-own').get()).exists, isFalse);
  });

  testWidgets('failed delete keeps the reflection and shows a retry message', (tester) async {
    final repository = _FailingDeleteRepository(
      initialPosts: [
        Post(
          id: 'own-fail',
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

    await tester.tap(find.byKey(const Key('delete_own_reflection_button_own-fail')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete_own_reflection_confirm_button')));
    await tester.pumpAndSettle();

    expect(find.text('A quiet guest reflection.'), findsOneWidget);
    expect(find.byKey(const Key('delete_own_reflection_failed_snackbar')), findsOneWidget);
  });
}

class _GuestProfile extends MemberProfileNotifier {
  @override
  MemberProfile build() => const MemberProfile.guest();
}

class _FailingDeleteRepository extends LocalPostRepository {
  _FailingDeleteRepository({super.initialPosts});

  @override
  Future<void> deletePost({required String postId}) async {
    throw StateError('delete failed');
  }
}
