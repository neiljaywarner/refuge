import 'dart:io';
import 'dart:ui' as ui;

import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/core/firebase/bema_firebase_options.dart';
import 'package:refuge4serverpod/src/core/firebase/firebase_initializer.dart';
import 'package:refuge4serverpod/src/features/auth/data/auth_repository.dart';
import 'package:refuge4serverpod/src/features/auth/domain/auth_exception.dart';
import 'package:refuge4serverpod/src/features/auth/presentation/bema_password_reset_dialog.dart';
import 'package:refuge4serverpod/src/features/auth/presentation/simple_sign_in_screen.dart';
import 'package:refuge4serverpod/src/features/bema_weekly/bema_weekly_post_body.dart';
import 'package:refuge4serverpod/src/features/bema_weekly/bema_weekly_study.dart';
import 'package:refuge4serverpod/src/features/branding/domain/community_brand_config.dart';
import 'package:refuge4serverpod/src/features/branding/presentation/brand_config_provider.dart';

const _saveShots = bool.fromEnvironment('BEMA_AUTH_SHOTS');

void main() {
  setUpAll(() async {
    if (!_saveShots) return;
    final root = Platform.environment['FLUTTER_ROOT'];
    if (root == null) return;
    final file = File('$root/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf');
    if (!file.existsSync()) return;
    final loader = FontLoader('Roboto')
      ..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
    await loader.load();
  });

  test('bema auth uses the bemademo project and Belong options stay put', () {
    expect(BemaFirebaseOptions.projectId, 'bemademo');
    expect(BemaFirebaseOptions.authDomain, 'bemademo.firebaseapp.com');
    expect(BemaFirebaseOptions.passwordResetContinueUrl, 'https://bemademo.web.app/');
    expect(BemaFirebaseOptions.web.projectId, 'bemademo');
    expect(BemaFirebaseOptions.web.authDomain, 'bemademo.firebaseapp.com');
    expect(BemaFirebaseOptions.web.messagingSenderId, '470546941786');
    expect(FirebaseInitializer.webOptions.projectId, 'belongonthespectrum');
    expect(FirebaseInitializer.webOptions.authDomain, 'belongonthespectrum.firebaseapp.com');
    expect(FirebaseInitializer.androidOptions.projectId, 'belongonthespectrum');
  });

  test('bema auth copy names the discussion group', () {
    final wrong = AuthException.fromFirebase(fb.FirebaseAuthException(code: 'wrong-password'));
    final bema = visibleAuthError(wrong, bema: true);
    final belong = visibleAuthError(wrong, bema: false);

    expect(bema, contains('BEMA Discussion Group'));
    expect(bema, contains('Forgotten password?'));
    expect(bema.toLowerCase(), isNot(contains('belong')));
    expect(bema.toLowerCase(), isNot(contains('magic link')));
    expect(belong, contains('magic link'));

    final invalidCred = visibleAuthError(
      AuthException.fromFirebase(fb.FirebaseAuthException(code: 'invalid-credential')),
      bema: true,
    );
    expect(invalidCred, contains('BEMA Discussion Group'));
    expect(invalidCred.toLowerCase(), isNot(contains('malformed')));

    final rawFirebase = visibleAuthError(
      AuthException.fromFirebase(
        fb.FirebaseAuthException(
          code: 'internal-error',
          message:
              'The supplied auth credential is incorrect, malformed or has expired.',
        ),
      ),
      bema: true,
    );
    expect(rawFirebase, contains('BEMA Discussion Group'));
    expect(rawFirebase.toLowerCase(), isNot(contains('malformed')));

    final notFound = visibleAuthError(
      AuthException.fromFirebase(fb.FirebaseAuthException(code: 'user-not-found')),
      bema: true,
    );
    expect(notFound, contains('BEMA Discussion Group'));
    expect(notFound.toLowerCase(), isNot(contains('fellowship')));

    final sent = passwordResetSentMessage('tester@example.com', bema: true);
    expect(sent, 'We sent a BEMA Discussion Group password reset link to tester@example.com.');
    expect(
      passwordResetSentMessage('tester@example.com', bema: false),
      'Password reset instructions have been sent to tester@example.com.',
    );
  });

  testWidgets('signed-out bema wall and password reset name the group', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_bemaApp(home: const SimpleSignInScreen(firebaseReady: false)));
    await tester.pumpAndSettle();

    expect(find.text('Sign in to BEMA Discussion Group'), findsOneWidget);
    expect(find.textContaining('[DEV]'), findsNothing);
    expect(
      find.text('We email a BEMA Discussion Group link to choose a new password.'),
      findsOneWidget,
    );
    _expectNoBelongCopy();
    await _shot(tester, '01-signed-out');

    await tester.tap(find.byKey(const Key('sign_in_forgot_password')));
    await tester.pumpAndSettle();
    expect(find.text('Reset your BEMA Discussion Group password'), findsOneWidget);
    _expectNoBelongCopy();
    await _shot(tester, '02-forgot-password');

    await tester.enterText(
      find.byKey(const Key('auth_reset_password_email_field')),
      'tester@example.com',
    );
    await tester.tap(find.byKey(const Key('auth_send_password_reset_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bema_password_reset_confirmation')), findsOneWidget);
    expect(
      find.text('We sent a BEMA Discussion Group password reset link to tester@example.com.'),
      findsOneWidget,
    );
    _expectNoBelongCopy();
    await _shot(tester, '03-reset-sent');
  });

  testWidgets('a wrong password on the bema reset dialog names the group', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _bemaApp(
        repository: _WrongPasswordReset(),
        home: const BemaPasswordResetDialog(initialEmail: 'tester@example.com'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('auth_send_password_reset_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('bema_password_reset_error')), findsOneWidget);
    expect(find.textContaining('BEMA Discussion Group'), findsWidgets);
    expect(find.textContaining('magic link'), findsNothing);
    _expectNoBelongCopy();
    await _shot(tester, '04-wrong-password');
  });

  testWidgets('the weekly post no longer says it follows episode 183', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 1100);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark, fontFamily: 'Roboto'),
        home: const Scaffold(
          body: SingleChildScrollView(
            child: BemaWeeklyPostBody(
              study: bemaEpisode184,
              postId: 'bema-week-184',
              isContrast: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('It follows episode'), findsNothing);
    expect(find.textContaining('183'), findsNothing);
    expect(find.textContaining('This week is BEMA 184'), findsOneWidget);
    await _shot(tester, '05-weekly-post');
  });
}

class _WrongPasswordReset extends InMemoryAuthRepository {
  @override
  Future<void> sendPasswordResetEmail({required String email}) {
    throw fb.FirebaseAuthException(code: 'wrong-password');
  }
}

Widget _bemaApp({required Widget home, AuthRepository? repository}) {
  return ProviderScope(
    overrides: [
      communityBrandConfigProvider.overrideWithValue(const CommunityBrandConfig.bema()),
      appFlavorProvider.overrideWithValue(AppFlavor.dev),
      authRepositoryProvider.overrideWithValue(repository ?? InMemoryAuthRepository()),
    ],
    child: MaterialApp(
      theme: ThemeData(brightness: Brightness.dark, fontFamily: 'Roboto'),
      home: home,
    ),
  );
}

void _expectNoBelongCopy() {
  final forbidden = RegExp(r'belong|refuge|autistic|sensory|calm tech', caseSensitive: false);
  for (final widget in find.byType(Text).evaluate()) {
    final text = widget.widget;
    if (text is Text && text.data != null) {
      expect(forbidden.hasMatch(text.data!), isFalse, reason: text.data);
    }
  }
}

Future<void> _shot(WidgetTester tester, String name) async {
  if (!_saveShots) return;
  RenderRepaintBoundary? boundary;
  var best = 0.0;
  for (final candidate in tester.renderObjectList<RenderRepaintBoundary>(
    find.byType(RepaintBoundary),
  )) {
    final area = candidate.size.width * candidate.size.height;
    if (area >= best && area > 1000) {
      boundary = candidate;
      best = area;
    }
  }
  if (boundary == null) return;
  final image = await tester.runAsync(() => boundary!.toImage(pixelRatio: 1));
  if (image == null) return;
  final bytes = await tester.runAsync(() => image.toByteData(format: ui.ImageByteFormat.png));
  if (bytes == null) return;
  final file = File('/opt/cursor/artifacts/bema-auth-$name.png');
  await tester.runAsync(() => file.writeAsBytes(bytes.buffer.asUint8List()));
}
