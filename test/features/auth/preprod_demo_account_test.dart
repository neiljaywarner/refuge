import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/features/auth/domain/preprod_demo_account.dart';
import 'package:refuge4serverpod/src/features/auth/presentation/preprod_demo_account_button.dart';

void main() {
  group('preProdDemoAccountEnabled', () {
    test(
      'production is off even when the opt-in and credentials are present',
      () {
        expect(
          preProdDemoAccountEnabled(
            flavor: AppFlavor.prod,
            optIn: true,
            email: 'demo@example.invalid',
            password: 'demo-only',
          ),
          isFalse,
        );
      },
    );

    test('non-prod stays off unless the opt-in define is set', () {
      expect(
        preProdDemoAccountEnabled(
          flavor: AppFlavor.dev,
          optIn: false,
          email: 'demo@example.invalid',
          password: 'demo-only',
        ),
        isFalse,
      );
    });

    test('non-prod stays off when the demo credentials are missing', () {
      expect(
        preProdDemoAccountEnabled(
          flavor: AppFlavor.dev,
          optIn: true,
          email: '',
          password: 'x',
        ),
        isFalse,
      );
      expect(
        preProdDemoAccountEnabled(
          flavor: AppFlavor.dev,
          optIn: true,
          email: 'x',
          password: '  ',
        ),
        isFalse,
      );
    });

    test('non-prod with opt-in and credentials is on', () {
      for (final flavor in [AppFlavor.dev, AppFlavor.qa, AppFlavor.stg]) {
        expect(
          preProdDemoAccountEnabled(
            flavor: flavor,
            optIn: true,
            email: 'demo@example.invalid',
            password: 'demo-only',
          ),
          isTrue,
          reason: flavor.slug,
        );
      }
    });

    test('default test build has no opt-in, so the compiled config is off', () {
      expect(preProdDemoAccountConfig.enabledFor(AppFlavor.dev), isFalse);
      expect(preProdDemoAccountConfig.enabledFor(AppFlavor.prod), isFalse);
    });
  });

  group('PreProdDemoAccountButton', () {
    Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

    testWidgets('is absent in production config', (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        host(
          PreProdDemoAccountButton(
            flavor: AppFlavor.prod,
            config: const PreProdDemoAccountConfig(
              optIn: true,
              email: 'demo@example.invalid',
              password: 'demo-only',
            ),
            signIn: (_, _) async => calls++,
          ),
        ),
      );
      expect(find.text('Try Pre-Prod Demo Account'), findsNothing);
      expect(
        find.byKey(const Key('preprod_demo_account_button')),
        findsNothing,
      );
      expect(calls, 0);
    });

    testWidgets('is absent on dev when the opt-in is not set', (tester) async {
      await tester.pumpWidget(
        host(
          PreProdDemoAccountButton(
            flavor: AppFlavor.dev,
            config: const PreProdDemoAccountConfig(
              optIn: false,
              email: 'demo@example.invalid',
              password: 'demo-only',
            ),
            signIn: (_, _) async {},
          ),
        ),
      );
      expect(find.text('Try Pre-Prod Demo Account'), findsNothing);
    });

    testWidgets(
      'shows on pre-prod and signs in with the build-time demo account',
      (tester) async {
        final seen = <String>[];
        await tester.pumpWidget(
          host(
            PreProdDemoAccountButton(
              flavor: AppFlavor.dev,
              config: const PreProdDemoAccountConfig(
                optIn: true,
                email: 'demo@example.invalid',
                password: 'demo-only',
              ),
              signIn: (email, password) async => seen.add('$email|$password'),
            ),
          ),
        );
        expect(find.text('Try Pre-Prod Demo Account'), findsOneWidget);
        await tester.tap(find.byKey(const Key('preprod_demo_account_button')));
        await tester.pumpAndSettle();
        expect(seen, ['demo@example.invalid|demo-only']);
      },
    );

    testWidgets('shows a calm message when demo sign-in fails', (tester) async {
      await tester.pumpWidget(
        host(
          PreProdDemoAccountButton(
            flavor: AppFlavor.dev,
            config: const PreProdDemoAccountConfig(
              optIn: true,
              email: 'demo@example.invalid',
              password: 'demo-only',
            ),
            signIn: (_, _) async => throw Exception('nope'),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('preprod_demo_account_button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('preprod_demo_account_error')),
        findsOneWidget,
      );
    });
  });
}
