import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/constants/app_theme.dart';
import 'package:refuge4serverpod/src/features/auth/data/auth_repository.dart';
import 'package:refuge4serverpod/src/features/auth/domain/auth_session.dart';
import 'package:refuge4serverpod/src/features/branding/domain/community_brand_config.dart';
import 'package:refuge4serverpod/src/features/branding/presentation/brand_config_provider.dart';
import 'package:refuge4serverpod/src/features/profile/domain/member_profile.dart';
import 'package:refuge4serverpod/src/features/profile/presentation/first_visit_welcome_card.dart';
import 'package:refuge4serverpod/src/features/profile/presentation/member_profile_sheet.dart';
import 'package:refuge4serverpod/src/features/reflections/presentation/space_navigation_bar.dart';
import 'package:refuge4serverpod/src/features/sensory_themes/domain/sensory_mode.dart';

void main() {
  const bema = CommunityBrandConfig.bema();
  const belong = CommunityBrandConfig.belong();

  test('belong welcome and placeholder copy stays on fellowship wording', () {
    expect(belong.firstVisitGreetingPrompt, contains('Start Here'));
    expect(belong.firstVisitGreetingHint, contains('congregation'));
    expect(belong.defaultMemberDisplayName, 'Fellowship Member');

    const profile = MemberProfile(
      displayName: 'Fellowship Member',
      email: 'member@belongonthespectrum.com',
      bio: '',
      comfortBadges: [],
      isSignedIn: true,
    );
    expect(profile.profileDialogTitle(belong), 'Fellowship Member');
    expect(profile.avatarInitials(belong), 'FM');
  });

  test('bema welcome and profile copy avoids fellowship wording', () {
    expect(bema.firstVisitGreetingPrompt, isNot(contains('Start Here')));
    expect(bema.firstVisitGreetingHint, isNot(contains('congregation')));
    expect(bema.firstVisitGreetingHint, isNot(contains('fellowship')));

    const profile = MemberProfile(
      displayName: 'Fellowship Member',
      email: 'tester@example.com',
      bio: '',
      comfortBadges: [],
      isSignedIn: true,
    );
    expect(profile.profileDialogTitle(bema), 'Discussion Group Member');
    expect(profile.avatarInitials(bema), 'M');
  });

  testWidgets('bema first-visit welcome card shows discussion-group copy', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          communityBrandConfigProvider.overrideWithValue(bema),
          authRepositoryProvider.overrideWithValue(
            InMemoryAuthRepository(
              initialSession: AuthSession(
                userId: 'uid-bema',
                displayName: 'Fellowship Member',
                email: 'tester@example.com',
                bio: '',
                comfortBadges: const [],
                isSignedIn: true,
                authMethod: 'in_memory_password',
                emailVerified: true,
              ),
            ),
          ),
        ],
        child: MaterialApp(home: FirstVisitWelcomeCard(onFinished: () {})),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Start Here'), findsNothing);
    expect(find.textContaining('congregation'), findsNothing);
    expect(find.textContaining('fellowship'), findsNothing);
    expect(find.text('How should we greet you in the member directory?'), findsOneWidget);
  });

  testWidgets('belong first-visit welcome card keeps Start Here copy', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [communityBrandConfigProvider.overrideWithValue(belong)],
        child: MaterialApp(home: FirstVisitWelcomeCard(onFinished: () {})),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        'How should we greet you in Start Here and the member directory?',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'Optional congregation helps fellowship hosts welcome visitors. '
        'You can change this anytime in your profile.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('bema space switcher semantics avoid fellowship label', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [communityBrandConfigProvider.overrideWithValue(bema)],
        child: MaterialApp(
          theme: SensoryThemeData.getTheme(SensoryMode.contrast),
          home: Scaffold(
            body: SpaceNavigationBar(
              selectedSpace: 'study',
              onSelectSpace: (_) {},
              onBackToSpaces: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final switcherSemantics = find.ancestor(
      of: find.byKey(const Key('space_switcher_popup_button')),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            (widget.properties.label ?? '').startsWith('Switch '),
      ),
    );
    final label = tester.widget<Semantics>(switcherSemantics).properties.label ?? '';
    expect(label.toLowerCase(), isNot(contains('fellowship')));
    expect(label, contains('Switch space'));
  });

  testWidgets('belong space switcher keeps fellowship semantics', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [communityBrandConfigProvider.overrideWithValue(belong)],
        child: MaterialApp(
          theme: SensoryThemeData.getTheme(SensoryMode.sage),
          home: Scaffold(
            body: SpaceNavigationBar(
              selectedSpace: 'general_chat',
              onSelectSpace: (_) {},
              onBackToSpaces: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final switcherSemantics = find.ancestor(
      of: find.byKey(const Key('space_switcher_popup_button')),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            (widget.properties.label ?? '').startsWith('Switch '),
      ),
    );
    final label = tester.widget<Semantics>(switcherSemantics).properties.label ?? '';
    expect(label.toLowerCase(), contains('fellowship'));
  });

  testWidgets('bema profile dialog title uses discussion-group member', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          communityBrandConfigProvider.overrideWithValue(bema),
          authRepositoryProvider.overrideWithValue(
            InMemoryAuthRepository(
              initialSession: AuthSession(
                userId: 'uid-bema-profile',
                displayName: 'Fellowship Member',
                email: 'tester@example.com',
                bio: '',
                comfortBadges: const [],
                isSignedIn: true,
                authMethod: 'in_memory_password',
                emailVerified: true,
              ),
            ),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: MemberProfileDialog())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Discussion Group Member'), findsOneWidget);
    expect(find.text('Fellowship Member'), findsNothing);
  });
}