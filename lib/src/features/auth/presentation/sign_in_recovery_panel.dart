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
    this.forgotPasswordHelp = VerifyEmailCopy.forgotPasswordHelp,
    this.showForgotButton = true,
  });

  /// True when this flavor lets an unverified member into Home.
  final bool canUseAppWhileWaiting;

  /// Opens the password-reset screen. Null when Firebase is not ready.
  final VoidCallback? onForgotPassword;

  /// Plain sentence under the forgot-password button.
  final String forgotPasswordHelp;

  /// False when the sign-in form already has its own reset button.
  final bool showForgotButton;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    return Padding(
      key: const Key('sign_in_recovery_panel'),
      padding: const .only(top: 12),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          if (showForgotButton)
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
