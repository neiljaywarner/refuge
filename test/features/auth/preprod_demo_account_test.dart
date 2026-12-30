import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/features/auth/data/preprod_demo_token_client.dart';
import 'package:refuge4serverpod/src/features/auth/domain/preprod_demo_account.dart';
import 'package:refuge4serverpod/src/features/auth/presentation/preprod_demo_account_button.dart';

String _jwt(int exp) {
  String part(Map<String, Object?> value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  return '${part({'alg': 'HS256'})}.${part({'sub': kPreProdDemoUserId, 'exp': exp})}.sig';
}

void main() {
  group('preProdDemoAccountEnabled', () {
    test('production is off even when the opt-in is set', () {
      expect(preProdDemoAccountEnabled(flavor: AppFlavor.prod, optIn: true), isFalse);
    });

    test('non-prod stays off unless the opt-in define is set', () {
      expect(preProdDemoAccountEnabled(flavor: AppFlavor.dev, optIn: false), isFalse);
    });

    test('non-prod with opt-in is on', () {
      for (final flavor in [AppFlavor.dev, AppFlavor.qa, AppFlavor.stg]) {
        expect(preProdDemoAccountEnabled(flavor: flavor, optIn: true), isTrue, reason: flavor.slug);
      }
    });

    test('default test build has no opt-in, so the compiled config is off', () {
      expect(preProdDemoAccountConfig.enabledFor(AppFlavor.dev), isFalse);
      expect(preProdDemoAccountConfig.enabledFor(AppFlavor.prod), isFalse);
    });
  });

  group('PreProdDemoTokenClient', () {
    test('posts to /api/auth/demo-token without credentials and parses the session', () async {
      late http.Request seen;
      final token = _jwt(1798500000);
      final client = PreProdDemoTokenClient(
        gatewayBaseUrl: 'https://preprod.example.invalid/',
        httpClient: MockClient((request) async {
          seen = request;
          return http.Response(jsonEncode({'token': token, 'userId': kPreProdDemoUserId}), 200);
        }),
      );
      final session = await client.fetchSession();
      expect(seen.method, 'POST');
      expect(seen.url, Uri.parse('https://preprod.example.invalid/api/auth/demo-token'));
      expect(seen.body, isEmpty);
      expect(seen.headers.containsKey('authorization'), isFalse);
      expect(session.token, token);
      expect(session.userId, kPreProdDemoUserId);
      expect(
        session.expiresAt,
        DateTime.fromMillisecondsSinceEpoch(1798500000 * 1000, isUtc: true),
      );
    });

    test('404 means the demo route is disabled on that gateway', () async {
      final client = PreProdDemoTokenClient(
        gatewayBaseUrl: 'https://preprod.example.invalid',
        httpClient: MockClient((_) async => http.Response('not found', 404)),
      );
      await expectLater(
        client.fetchSession(),
        throwsA(
          isA<PreProdDemoTokenException>()
              .having((e) => e.statusCode, 'statusCode', 404)
              .having((e) => e.unavailable, 'unavailable', isTrue),
        ),
      );
    });

    test('rejects a malformed body, a missing token, and another user', () async {
      for (final body in [
        'not json',
        '[]',
        jsonEncode({'userId': kPreProdDemoUserId}),
        jsonEncode({'token': ''}),
        jsonEncode({'token': _jwt(1), 'userId': 'someone-else'}),
      ]) {
        final client = PreProdDemoTokenClient(
          gatewayBaseUrl: 'https://preprod.example.invalid',
          httpClient: MockClient((_) async => http.Response(body, 200)),
        );
        await expectLater(
          client.fetchSession(),
          throwsA(isA<PreProdDemoTokenException>()),
          reason: body,
        );
      }
    });
  });

  group('preProdDemoSessionEndsOnSignIn', () {
    test('a real member signing in ends an active demo session', () {
      expect(
        preProdDemoSessionEndsOnSignIn(demoActive: true, demoEnabled: true, memberSignedIn: true),
        isTrue,
      );
    });

    test('a signed-out Firebase session keeps the demo session', () {
      expect(
        preProdDemoSessionEndsOnSignIn(demoActive: true, demoEnabled: true, memberSignedIn: false),
        isFalse,
      );
    });

    test('nothing ends when no demo session is active or the demo is disabled', () {
      expect(
        preProdDemoSessionEndsOnSignIn(demoActive: false, demoEnabled: true, memberSignedIn: true),
        isFalse,
      );
      expect(
        preProdDemoSessionEndsOnSignIn(demoActive: true, demoEnabled: false, memberSignedIn: true),
        isFalse,
      );
    });
  });

  group('PreProdDemoSessionStore', () {
    test('holds the session in memory and notifies listeners', () {
      final store = PreProdDemoSessionStore();
      var notified = 0;
      store.addListener(() => notified++);
      expect(store.isActive, isFalse);
      store.start(const PreProdDemoSession(token: 'demo-token'));
      expect(store.isActive, isTrue);
      expect(store.session?.userId, kPreProdDemoUserId);
      store.clear();
      expect(store.isActive, isFalse);
      expect(notified, 2);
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
            config: const PreProdDemoAccountConfig(optIn: true),
            signIn: () async => calls++,
          ),
        ),
      );
      expect(find.text('Try the demo'), findsNothing);
      expect(find.text('Try Pre-Prod Demo Account'), findsNothing);
      expect(find.byKey(const Key('preprod_demo_account_button')), findsNothing);
      expect(calls, 0);
    });

    testWidgets('is absent on dev when the opt-in is not set', (tester) async {
      await tester.pumpWidget(
        host(
          PreProdDemoAccountButton(
            flavor: AppFlavor.dev,
            config: const PreProdDemoAccountConfig(optIn: false),
            signIn: () async {},
          ),
        ),
      );
      expect(find.text('Try the demo'), findsNothing);
      expect(find.text('Try Pre-Prod Demo Account'), findsNothing);
    });

    testWidgets('shows on pre-prod and starts a gateway demo session', (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        host(
          PreProdDemoAccountButton(
            flavor: AppFlavor.dev,
            config: const PreProdDemoAccountConfig(optIn: true),
            signIn: () async => calls++,
          ),
        ),
      );
      expect(find.text('Try the demo'), findsOneWidget);
      expect(find.textContaining('pre-prod'), findsNothing);
      expect(find.textContaining('Pre-Prod'), findsNothing);
      await tester.tap(find.byKey(const Key('preprod_demo_account_button')));
      await tester.pumpAndSettle();
      expect(calls, 1);
    });

    testWidgets('shows a calm message when the demo session cannot start', (tester) async {
      await tester.pumpWidget(
        host(
          PreProdDemoAccountButton(
            flavor: AppFlavor.dev,
            config: const PreProdDemoAccountConfig(optIn: true),
            signIn: () async => throw const PreProdDemoTokenException(404, 'off'),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('preprod_demo_account_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('preprod_demo_account_error')), findsOneWidget);
    });
  });
}
