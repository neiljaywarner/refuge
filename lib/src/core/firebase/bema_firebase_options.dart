import 'package:firebase_core/firebase_core.dart';

/// Public web client for the BEMA Firebase project (`bemademo`).
///
/// Hosting already serves this project's api key from
/// `https://bemademo.web.app/__/firebase/init.json`. The web app id is not in
/// that file until a Web app is registered, so the build passes it with
/// `--dart-define=BEMA_FIREBASE_APP_ID`. Belong options stay in
/// [FirebaseInitializer].
class BemaFirebaseOptions {
  const BemaFirebaseOptions._();

  static const projectId = 'bemademo';

  static const authDomain = 'bemademo.firebaseapp.com';

  /// Where a password-reset link should return the member.
  static const passwordResetContinueUrl = 'https://bemademo.web.app/';

  /// Where a magic-link sign-in should open.
  static const magicLinkContinueUrl = 'https://bemademo.web.app/auth';

  static const webAppId = String.fromEnvironment('BEMA_FIREBASE_APP_ID');

  static const web = FirebaseOptions(
    apiKey: 'AIzaSyA98bFdokvG6KHxM_8lFWlGst2uLsdMBY4',
    appId: webAppId,
    messagingSenderId: '470546941786',
    projectId: projectId,
    authDomain: authDomain,
    storageBucket: 'bemademo.firebasestorage.app',
  );

  static bool get hasWebAppId => webAppId.isNotEmpty;
}
