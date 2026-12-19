import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/core/firebase/organizer_remote_config_service.dart';
import 'package:refuge4serverpod/src/features/about/presentation/about_refuge_dialog.dart';
import 'package:refuge4serverpod/src/features/auth/presentation/simple_sign_in_screen.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/post_repository.dart';
import 'package:refuge4serverpod/src/home_screen.dart';
import 'package:refuge4serverpod/src/features/branding/domain/community_brand_config.dart';
import 'package:refuge4serverpod/src/features/branding/presentation/brand_config_provider.dart';

void main() {
  test('the default compilation stays the Belong brand', () {
    expect(kIsBemaBrand, isFalse);
    expect(CommunityBrandConfig.resolve().fullName, 'Belong on the Spectrum');
    expect(const CommunityBrandConfig.bema().visibleSpaceSlugs, [
      'study',
      'prayer',
      'resources_videos',
    ]);
    expect(signInWallTitle(AppFlavor.dev), '[DEV] Sign in to Belong on the Spectrum PREVIEW');
    expect(
      signInWallTitle(AppFlavor.dev, brand: const CommunityBrandConfig.bema()),
      'Sign in to BEMA Discussion Group',
    );
  });

  test('organizer welcome stays Belong unless the brand is bema', () {
    final belong = ProviderContainer();
    addTearDown(belong.dispose);
    expect(
      belong.read(organizerRemoteConfigProvider).welcomeTitle,
      'Welcome to Belong on the Spectrum',
    );

    final bema = ProviderContainer(
      overrides: [
        communityBrandConfigProvider.overrideWithValue(const CommunityBrandConfig.bema()),
      ],
    );
    addTearDown(bema.dispose);
    expect(
      bema.read(organizerRemoteConfigProvider).welcomeTitle,
      'Welcome to the BEMA Discussion Group',
    );
  });

  testWidgets('the firebase footer hides forgot password only for bema', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: firebaseSignInRecoveryFooter(canUseAppWhileWaiting: true, bema: false)),
    );
    expect(find.byKey(const Key('sign_in_forgot_password')), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(home: firebaseSignInRecoveryFooter(canUseAppWhileWaiting: true, bema: true)),
    );
    expect(find.byKey(const Key('sign_in_forgot_password')), findsNothing);
    expect(find.byKey(const Key('sign_in_forgot_password_help')), findsOneWidget);
    expect(
      find.text('We email a BEMA Discussion Group link to choose a new password.'),
      findsOneWidget,
    );
  });

  testWidgets('bema sign-in does not say Belong and keeps the offline password button', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          communityBrandConfigProvider.overrideWithValue(const CommunityBrandConfig.bema()),
          appFlavorProvider.overrideWithValue(AppFlavor.dev),
        ],
        child: const MaterialApp(home: SimpleSignInScreen(firebaseReady: false)),
      ),
    );
    await tester.pump();

    expect(find.text('Sign in to BEMA Discussion Group'), findsOneWidget);
    expect(find.textContaining('[DEV]'), findsNothing);
    expect(find.byKey(const Key('sign_in_forgot_password')), findsOneWidget);
    final forbidden = RegExp(r'belong|refuge|autistic|calm tech', caseSensitive: false);
    for (final widget in tester.allWidgets) {
      if (widget is Text && widget.data != null) {
        expect(forbidden.hasMatch(widget.data!), isFalse, reason: widget.data);
      }
    }
  });

  testWidgets('the about dialog uses the bema name and hides the version', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          communityBrandConfigProvider.overrideWithValue(const CommunityBrandConfig.bema()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showAboutRefugeDialog(
                  context,
                  primaryColor: const Color(0xFF2EA4F9),
                  isContrast: false,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('About BEMA Discussion Group'), findsWidgets);
    expect(find.bySemanticsLabel('About BEMA Discussion Group'), findsWidgets);
    expect(find.textContaining('Belong on the Spectrum'), findsNothing);
    expect(find.textContaining('Vote & Feedback'), findsNothing);
  });

  test('the about control and the dialog title use the same words', () {
    expect(aboutActionLabel(const CommunityBrandConfig.belong()), 'About Belong');
    expect(aboutActionLabel(const CommunityBrandConfig.bema()), 'About BEMA Discussion Group');
  });

  testWidgets('the home about button matches the dialog title for each brand', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));

    Future<void> pump(CommunityBrandConfig brand) async {
      await tester.binding.setSurfaceSize(const Size(1200, 1600));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            communityBrandConfigProvider.overrideWithValue(brand),
            postRepositoryProvider.overrideWithValue(LocalPostRepository()),
          ],
          child: const MaterialApp(home: RefugeHomeScreen()),
        ),
      );
      await tester.pump();
    }

    await pump(const CommunityBrandConfig.belong());
    expect(find.byTooltip('About Belong'), findsOneWidget);

    await pump(const CommunityBrandConfig.bema());
    expect(find.byTooltip('About BEMA Discussion Group'), findsOneWidget);
    expect(find.byTooltip('About Belong'), findsNothing);

    await tester.tap(find.byTooltip('About BEMA Discussion Group'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('About BEMA Discussion Group'), findsWidgets);
  });
}
