import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/main.dart';
import 'package:refuge4serverpod/src/features/auth/data/auth_repository.dart';
import 'package:refuge4serverpod/src/features/auth/domain/auth_session.dart';

class _SignedInProfile extends MemberProfileNotifier {
  @override
  MemberProfile build() => const MemberProfile(
    displayName: 'Fellow Member',
    email: 'member@example.com',
    bio: '',
    comfortBadges: [],
    isSignedIn: true,
  );
}

void main() {
  for (final signedIn in [false, true]) {
    final who = signedIn ? 'signed in' : 'demo';
    testWidgets('phone search clears and accepts new input ($who)', (tester) async {
      final semantics = tester.ensureSemantics();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final posts = [
        Post(
          id: 'prayer',
          authorName: 'David M.',
          spaceKey: 'prayer',
          toneTag: '[Prayer Request]',
          content: 'Please pray with us this week.',
          timestamp: DateTime.now(),
          reactions: const {},
          isDemo: !signedIn,
        ),
        Post(
          id: 'quiet',
          authorName: 'Elena R.',
          spaceKey: 'prayer',
          toneTag: '[Question]',
          content: 'A quiet walk by the water.',
          timestamp: DateTime.now(),
          reactions: const {},
          isDemo: !signedIn,
        ),
      ];
      final repo = LocalPostRepository(isDevMode: false, initialPosts: posts);
      await tester.pumpWidget(
        RefugeApp(
          repository: repo,
          enforceSignIn: false,
          overrides: <Override>[
            authRepositoryProvider.overrideWithValue(
              signedIn
                  ? InMemoryAuthRepository(
                      initialSession: AuthSession(
                        userId: 'uid-search',
                        displayName: 'Fellow Member',
                        email: 'member@example.com',
                        bio: '',
                        comfortBadges: const [],
                        isSignedIn: true,
                        authMethod: 'in_memory_password',
                        emailVerified: true,
                      ),
                    )
                  : InMemoryAuthRepository(),
            ),
            appFlavorProvider.overrideWithValue(AppFlavor.dev),
            if (signedIn) memberProfileProvider.overrideWith(_SignedInProfile.new),
          ],
          homeOverride: RefugeHomeScreen(repository: repo),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Search').last);
      await tester.pumpAndSettle();

      final field = find.byKey(const Key('community_search_text_field'));
      expect(field, findsOneWidget);
      await tester.tap(field);
      await tester.enterText(field, 'prayer');
      await tester.pumpAndSettle();
      final search = find.byType(CommunitySearchView);
      expect(
        find.descendant(of: search, matching: find.text('Please pray with us this week.')),
        findsOneWidget,
      );

      final avatar = find.byKey(const Key('belong_profile_avatar_button'));
      if (signedIn) {
        expect(avatar, findsOneWidget);
        final profile = tester.getSemantics(avatar).getSemanticsData();
        expect(profile.identifier, 'profile_avatar_button');
        // Flutter web renders these strings as transparent DOM text. Extra
        // lines overflow the 28dp avatar and intercept taps below it.
        expect(profile.label, 'Member Profile');
        expect(profile.tooltip, isEmpty);
        expect(profile.hint, isEmpty);
        expect(profile.hasAction(SemanticsAction.tap), isTrue);
      }

      int? currentClient() {
        int? client;
        for (final call in tester.testTextInput.log) {
          if (call.method == 'TextInput.setClient') {
            client = (call.arguments as List<dynamic>)[0] as int;
          } else if (call.method == 'TextInput.clearClient') {
            client = null;
          }
        }
        return client;
      }

      final detachedClient = currentClient();
      expect(detachedClient, isNotNull);

      final clear = find.descendant(of: search, matching: find.byIcon(Icons.clear_rounded));
      final clearCenter = tester.getCenter(clear);
      await tester.tapAt(clearCenter);
      await tester.pumpAndSettle();

      expect(find.byType(MemberProfileDialog), findsNothing);
      final controller = tester.widget<TextField>(field).controller!;
      expect(controller.text, isEmpty);
      expect(
        find.descendant(of: search, matching: find.text('A quiet walk by the water.')),
        findsOneWidget,
      );

      final editable = tester.state<EditableTextState>(
        find.descendant(of: field, matching: find.byType(EditableText)),
      );
      expect(editable.widget.focusNode.hasFocus, isTrue);
      expect(tester.testTextInput.hasAnyClients, isTrue);

      // Pressing clear on web detaches the previous browser input's listeners.
      // Flutter's test input does not emulate that, so drop typing sent to the
      // detached session, as the browser engine does.
      final activeClient = currentClient();
      if (activeClient != null && activeClient != detachedClient) {
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(text: 'quiet', selection: TextSelection.collapsed(offset: 5)),
        );
      }
      await tester.pumpAndSettle();
      expect(controller.text, 'quiet');
      expect(find.descendant(of: field, matching: find.text('quiet')), findsOneWidget);
      expect(
        find.descendant(of: search, matching: find.text('A quiet walk by the water.')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: search, matching: find.text('Please pray with us this week.')),
        findsNothing,
      );
      if (signedIn) {
        // The avatar must remain available to screen readers.
        tester.semantics.tap(
          find.semantics.byPredicate((node) => node.identifier == 'profile_avatar_button'),
        );
        await tester.pumpAndSettle();
        expect(find.byType(MemberProfileDialog), findsOneWidget);
      }

      semantics.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }
}
