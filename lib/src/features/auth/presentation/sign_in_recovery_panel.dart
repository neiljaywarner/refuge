import 'package:flutter/material.dart';

import 'verify_email_copy.dart';

/// Forgot-password and resend-verification guidance on the sign-in wall.
///
/// The Firebase form still has its own "Forgotten password?" control. This
/// panel states the same path in plain language, plus what to do when the
/// verification email has not arrived.
class SignInRecoveryPanel extends StatelessWidget {
  const SignInRecoveryPanel({
    super.key,
    required this.canUseAppWhileWaiting,
    this.onForgotPassword,
    this.showForgotPasswordButton = true,
    this.forgotPasswordHelp = VerifyEmailCopy.forgotPasswordHelp,
  });

  /// True when this flavor lets an unverified member into Home.
  final bool canUseAppWhileWaiting;

  /// Opens the password-reset screen. Null when Firebase is not ready.
  final VoidCallback? onForgotPassword;

  /// False when the host form already shows a forgot-password control.
  ///
  /// Defaults to true, which is the Belong path. The BEMA Firebase footer
  /// passes false because that form already has its own link. The offline
  /// wall has no form, so it keeps this button.
  final bool showForgotPasswordButton;

  /// Plain sentence under the forgot-password control.
  ///
  /// Belong keeps [VerifyEmailCopy.forgotPasswordHelp]. The BEMA wall passes
  /// [VerifyEmailCopy.bemaForgotPasswordHelp].
  final String forgotPasswordHelp;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    return Padding(
      key: const Key('sign_in_recovery_panel'),
      padding: const .only(top: 12),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          if (showForgotPasswordButton)
            TextButton(
              key: const Key('sign_in_forgot_password'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: onForgotPassword,
              child: const Text(VerifyEmailCopy.forgotPasswordButton),
            ),
          Semantics(
            identifier: 'sign_in_forgot_password_help',
            label: forgotPasswordHelp,
            container: true,
            excludeSemantics: true,
            child: Text(
              forgotPasswordHelp,
              key: const Key('sign_in_forgot_password_help'),
              textAlign: TextAlign.center,
              style: style,
            ),
          ),
          const SizedBox(height: 12),
          Semantics(
            identifier: 'sign_in_resend_verification_help',
            label: VerifyEmailCopy.signInVerifyHelp(canUseAppWhileWaiting: canUseAppWhileWaiting),
            container: true,
            excludeSemantics: true,
            child: Text(
              VerifyEmailCopy.signInVerifyHelp(canUseAppWhileWaiting: canUseAppWhileWaiting),
              key: const Key('sign_in_resend_verification_help'),
              textAlign: TextAlign.center,
              style: style,
            ),
          ),
        ],
      ),
    );
  }
}
