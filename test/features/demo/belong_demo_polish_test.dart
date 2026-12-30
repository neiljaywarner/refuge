import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/core/presentation/demo_session_banner.dart';
import 'package:refuge4serverpod/src/features/auth/domain/preprod_demo_account.dart';
import 'package:refuge4serverpod/src/features/auth/presentation/simple_sign_in_screen.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/post_repository.dart';
import 'package:refuge4serverpod/src/home_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    preProdDemoSessionStore.clear();
  });

  tearDown(preProdDemoSessionStore.clear);

  Future<void> pumpHome(
    WidgetTester tester, {
    Size size = const Size(360, 800),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    final repository = LocalPostRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appFlavorProvider.overrideWithValue(AppFlavor.dev),
          postRepositoryProvider.overrideWithValue(repository),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child ?? const SizedBox.shrink(),
          ),
          home: RefugeHomeScreen(repository: repository),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('narrow header keeps Belong readable and actions on screen', (tester) async {
    await pumpHome(tester, textScale: 1.3);

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('belong_app_bar_short_name')), findsOneWidget);
    expect(find.text('Belong'), findsWidgets);
    expect(find.text('[DEV]'), findsNothing);
    expect(find.byKey(const Key('flavor_environment_chip_DEV')), findsNothing);

    final title = tester.getRect(find.byKey(const Key('belong_app_bar_short_name')));
    expect(title.width, greaterThan(40));
    expect(
      tester.getSize(find.byKey(const Key('belong_app_bar_short_name'))).height,
      greaterThan(12),
    );
    expect(title.left, greaterThanOrEqualTo(0));

    final signIn = find.byKey(const Key('home_top_bar_sign_in_button'));
    expect(signIn, findsOneWidget);
    final signInRect = tester.getRect(signIn);
    expect(signInRect.right, lessThanOrEqualTo(360.5));
    expect(signInRect.left, greaterThan(title.right));
  });

  testWidgets('saved-post Undo notice auto-dismisses after four seconds', (tester) async {
    await pumpHome(tester, size: const Size(430, 1200));

    await tester.tap(find.byKey(const Key('save_post_button_1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Undo'), findsOneWidget);
    final snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(snackBar.persist, isFalse);
    expect(snackBar.duration, const Duration(seconds: 4));

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('saved-post Undo notice still times out with accessible navigation', (tester) async {
    tester.view.physicalSize = const Size(430, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final repository = LocalPostRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [postRepositoryProvider.overrideWithValue(repository)],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(accessibleNavigation: true),
            child: child ?? const SizedBox.shrink(),
          ),
          home: RefugeHomeScreen(repository: repository),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('save_post_button_1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Undo'), findsOneWidget);

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('demo banner shows only for a demo session or the login path', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: DemoSessionBanner())));
    expect(find.byKey(const Key('demo_session_banner')), findsNothing);

    preProdDemoSessionStore.start(const PreProdDemoSession(token: 'demo-token'));
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: DemoSessionBanner())));
    await tester.pump();
    expect(find.byKey(const Key('demo_session_banner')), findsOneWidget);
    expect(find.text(demoSessionBannerMessage), findsOneWidget);

    await tester.tap(find.byKey(const Key('demo_session_banner_dismiss')));
    await tester.pump();
    expect(find.byKey(const Key('demo_session_banner')), findsNothing);

    preProdDemoSessionStore.clear();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: DemoSessionBanner(key: Key('login_demo_banner'), forceVisible: true)),
      ),
    );
    expect(find.byKey(const Key('demo_session_banner')), findsOneWidget);
  });

  testWidgets('sign-in wall hides developer badges and pre-prod labels', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appFlavorProvider.overrideWithValue(AppFlavor.dev)],
        child: const MaterialApp(home: SimpleSignInScreen(firebaseReady: false)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sign in to Belong on the Spectrum'), findsOneWidget);
    expect(find.text('[DEV]'), findsNothing);
    expect(find.byKey(const Key('flavor_environment_chip_DEV')), findsNothing);
    expect(find.textContaining('pre-prod'), findsNothing);
    expect(find.textContaining('Pre-Prod'), findsNothing);
    expect(find.textContaining('preprod'), findsNothing);
  });
}
