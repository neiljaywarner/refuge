import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_ui_auth/firebase_ui_auth.dart';

import '../domain/auth_exception.dart';

/// Routes Firebase UI inline errors through [visibleAuthError] for BEMA builds.
///
/// Belong keeps Firebase UI defaults by leaving [ErrorText.localizeError] unset.
void configureFirebaseUiAuthErrorLocalization({required bool bema}) {
  if (!bema) return;
  ErrorText.localizeError = (context, FirebaseAuthException exception) {
    return visibleAuthError(AuthException.fromFirebase(exception), bema: true);
  };
}