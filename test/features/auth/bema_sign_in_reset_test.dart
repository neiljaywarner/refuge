import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/features/auth/data/auth_repository.dart';
import 'package:refuge4serverpod/src/features/auth/domain/auth_exception.dart';
import 'package:refuge4serverpod/src/features/auth/presentation/bema_password_reset_dialog.dart';
import 'package:refuge4serverpod/src/features/auth/presentation/simple_sign_in_screen.dart';
import 'package:refuge4serverpod/src/features/branding/domain/community_brand_config.dart';
import 'package:refuge4serverpod/src/features/branding/presentation/brand_config_provider.dart';

void main() {
  test('bema reset confirmation names the discussion group', () {
    expect(
      bemaPasswordResetSentMessage('tester@example.com'),
      'We sent a BEMA Discussion Group password reset link to tester@example.com.',
    );
    expect(
      bemaPasswordResetSentMessage('tester@example.com').toLowerCase(),
      isNot(contains('belong')),
    );
  });

  testWidgets('bema sign-in wall shows one reset control and BEMA copy', (tester) async {
    await tester.pumpWidget(
      _brandApp(
        brand: const CommunityBrandConfig.bema(),
        home: const SimpleSignInScreen(firebaseReady: false),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sign in to BEMA Discussion Group'), findsOneWidget);
    expect(find.text('Forgot your password?'), findsOneWidget);
    expect(find.byKey(const Key('sign_in_forgot_password')), findsOneWidget);
    expect(
      find.text('We email a BEMA Discussion Group link to choose a new password.'),
      findsOneWidget,
    );
    expect(find.text('We email you a link to choose a new password.'), findsNothing);
    _expectNoBelongCopy(tester);

    await tester.tap(find.byKey(const Key('sign_in_forgot_password')));
    await tester.pumpAndSettle();
    expect(find.text('Reset your BEMA Discussion Group password'), findsOneWidget);
    expect(find.byKey(const Key('bema_password_reset_unavailable')), findsOneWidget);
    expect(
      find.text('BEMA Discussion Group password reset is unavailable until sign-in is connected.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('auth_send_password_reset_button')), findsNothing);
    expect(
      find.text('We sent a BEMA Discussion Group password reset link to tester@example.com.'),
      findsNothing,
    );
    _expectNoBelongCopy(tester);
  });

  testWidgets('offline bema reset does not send or claim a link was sent', (tester) async {
    final repository = _RecordingReset();
    await tester.pumpWidget(
      _brandApp(
        brand: const CommunityBrandConfig.bema(),
        repository: repository,
        home: const SimpleSignInScreen(firebaseReady: false),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('sign_in_forgot_password')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('bema_password_reset_unavailable')), findsOneWidget);
    expect(find.byKey(const Key('auth_send_password_reset_button')), findsNothing);
    expect(find.byKey(const Key('bema_password_reset_confirmation')), findsNothing);
    expect(repository.emails, isEmpty);
    _expectNoBelongCopy(tester);
  });

  testWidgets('ready bema reset sends and confirms with discussion group copy', (tester) async {
    final repository = _RecordingReset();
    await tester.pumpWidget(
      _brandApp(
        brand: const CommunityBrandConfig.bema(),
        repository: repository,
        home: const Scaffold(body: BemaPasswordResetDialog()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('auth_reset_password_email_field')),
      'tester@example.com',
    );
    await tester.tap(find.byKey(const Key('auth_send_password_reset_button')));
    await tester.pumpAndSettle();

    expect(repository.emails, ['tester@example.com']);
    expect(
      find.text('We sent a BEMA Discussion Group password reset link to tester@example.com.'),
      findsOneWidget,
    );
    _expectNoBelongCopy(tester);
  });

  testWidgets('bema reset confirmation does not reveal a missing account', (tester) async {
    await tester.pumpWidget(
      _brandApp(
        brand: const CommunityBrandConfig.bema(),
        repository: _MissingAccountReset(),
        home: const Scaffold(body: BemaPasswordResetDialog()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('auth_reset_password_email_field')),
      'tester@example.com',
    );
    await tester.tap(find.byKey(const Key('auth_send_password_reset_button')));
    await tester.pumpAndSettle();

    expect(
      find.text('We sent a BEMA Discussion Group password reset link to tester@example.com.'),
      findsOneWidget,
    );
    expect(find.textContaining('No account was found'), findsNothing);
    expect(find.byKey(const Key('bema_password_reset_error')), findsNothing);
    _expectNoBelongCopy(tester);
  });

  testWidgets('bema firebase footer keeps one reset control and BEMA help', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              TextButton(onPressed: () {}, child: const Text('Forgotten password?')),
              firebaseSignInRecoveryFooter(
                canUseAppWhileWaiting: true,
                bema: true,
                onForgotPassword: () {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Forgotten password?'), findsOneWidget);
    expect(find.text('Forgot your password?'), findsNothing);
    expect(find.byKey(const Key('sign_in_forgot_password')), findsNothing);
    expect(
      find.text('We email a BEMA Discussion Group link to choose a new password.'),
      findsOneWidget,
    );
    expect(find.textContaining('Belong'), findsNothing);
  });

  testWidgets('belong sign-in keeps both reset controls and Belong copy', (tester) async {
    await tester.pumpWidget(
      _brandApp(
        brand: const CommunityBrandConfig.belong(),
        home: const SimpleSignInScreen(firebaseReady: false),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('[DEV] Sign in to Belong on the Spectrum PREVIEW'), findsOneWidget);
    expect(find.text('Forgot your password?'), findsOneWidget);
    expect(find.byKey(const Key('sign_in_forgot_password')), findsOneWidget);
    expect(find.text('We email you a link to choose a new password.'), findsOneWidget);
    expect(find.textContaining('BEMA Discussion Group'), findsNothing);

    await tester.pumpWidget(
      MaterialApp(home: firebaseSignInRecoveryFooter(canUseAppWhileWaiting: true, bema: false)),
    );
    await tester.pump();

    expect(find.byKey(const Key('sign_in_forgot_password')), findsOneWidget);
    expect(find.text('Forgot your password?'), findsOneWidget);
    expect(find.text('We email you a link to choose a new password.'), findsOneWidget);
  });
}

Widget _brandApp({
  required CommunityBrandConfig brand,
  required Widget home,
  AuthRepository? repository,
}) => ProviderScope(
  overrides: [
    communityBrandConfigProvider.overrideWithValue(brand),
    appFlavorProvider.overrideWithValue(AppFlavor.dev),
    authRepositoryProvider.overrideWithValue(repository ?? InMemoryAuthRepository()),
  ],
  child: MaterialApp(home: home),
);

class _RecordingReset extends InMemoryAuthRepository {
  final emails = <String>[];

  @override
  Future<void> sendPasswordResetEmail({required String email}) async {
    emails.add(email);
    await super.sendPasswordResetEmail(email: email);
  }
}

class _MissingAccountReset extends InMemoryAuthRepository {
  @override
  Future<void> sendPasswordResetEmail({required String email}) async {
    throw const AuthException(
      code: 'user-not-found',
      message:
          'No account was found with this email. Please check your email or create an account.',
    );
  }
}

void _expectNoBelongCopy(WidgetTester tester) {
  final forbidden = RegExp(r'belong', caseSensitive: false);
  for (final widget in tester.allWidgets) {
    if (widget is Text && widget.data != null) {
      expect(forbidden.hasMatch(widget.data!), isFalse, reason: widget.data);
    }
  }
}
