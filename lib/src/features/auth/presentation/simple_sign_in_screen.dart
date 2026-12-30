import 'package:firebase_ui_auth/firebase_ui_auth.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/config/app_flavor.dart';
import '../../../core/presentation/demo_session_banner.dart';
import '../../../core/presentation/flavor_environment_chip.dart';
import '../../branding/domain/community_brand_config.dart';
import '../domain/preprod_demo_account.dart';
import '../../branding/presentation/brand_config_provider.dart';
import 'bema_password_reset_dialog.dart';
import 'preprod_demo_account_button.dart';
import 'sign_in_recovery_panel.dart';
import 'verify_email_copy.dart';

/// Title on the sign-in wall.
///
/// Register keeps the community name and drops "Sign in to", so the form
/// does not tell a new member they are signing in. A small badge next to the
/// title names a non-production flavor.
String signInWallTitle({bool registering = false, CommunityBrandConfig? brand}) {
  final community = brand?.fullName ?? 'Belong on the Spectrum';
  return registering ? community : 'Sign in to $community';
}

/// Footer under the Firebase email form.
///
/// The form already has its own forgot-password link, so this has no second
/// button. The offline wall builds [SignInRecoveryPanel] itself and keeps it.
SignInRecoveryPanel firebaseSignInRecoveryFooter({
  required bool canUseAppWhileWaiting,
  required bool bema,
}) => SignInRecoveryPanel(
  canUseAppWhileWaiting: canUseAppWhileWaiting,
  showForgotPasswordButton: false,
  forgotPasswordHelp: bema
      ? VerifyEmailCopy.bemaForgotPasswordHelp
      : VerifyEmailCopy.forgotPasswordHelp,
);

/// Flutter web drops plain Text inside the FirebaseUI scroll view, so the
/// sentence is on screen and missing from the accessibility tree. An
/// explicit label is what Maestro and screen readers can see.
Widget signInWallTitleText(BuildContext context, String title, {String? environmentTag}) => Padding(
  padding: const EdgeInsets.only(bottom: 8),
  child: Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    runSpacing: 4,
    children: [
      Semantics(
        identifier: 'sign_in_title',
        label: title,
        header: true,
        container: true,
        excludeSemantics: true,
        child: Text(
          title,
          key: const Key('sign_in_title'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
      if (environmentTag != null) FlavorEnvironmentChip(tag: environmentTag),
    ],
  ),
);

/// Minimal sign-in, essentially the firebase_ui_auth pub.dev example.
///
/// This is the whole route: no wrapper, no logo. Theme comes from the app's
/// [Theme]; [AuthGate] swaps to home (or the prod verify-email wall) when the
/// Firebase auth stream signs in.
class SimpleSignInScreen extends ConsumerWidget {
  const SimpleSignInScreen({super.key, this.firebaseReady = true});

  /// False in widget tests / offline builds where Firebase is not initialized.
  final bool firebaseReady;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flavor = ref.watch(appFlavorProvider);
    final brand = ref.watch(communityBrandConfigProvider);
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final titleText = signInWallTitleText(context, signInWallTitle(brand: brand));
    final showDemoBanner = preProdDemoAccountConfig.enabledFor(flavor);

    if (!firebaseReady) {
      return Scaffold(
        body: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + bottomInset),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      titleText,
                      if (showDemoBanner) const DemoSessionBanner(forceVisible: true),
                      const Text(
                        'Sign-in requires a connection to our authentication service.',
                        key: Key('sign_in_unavailable'),
                        textAlign: TextAlign.center,
                      ),
                      SignInRecoveryPanel(
                        canUseAppWhileWaiting: !flavor.isProduction,
                        forgotPasswordHelp: brand.isBema
                            ? VerifyEmailCopy.bemaForgotPasswordHelp
                            : VerifyEmailCopy.forgotPasswordHelp,
                        onForgotPassword: brand.isBema
                            ? () => showBemaPasswordResetDialog(context, canSendReset: false)
                            : null,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SignInScreen(
      providers: [EmailAuthProvider()],
      showPasswordVisibilityToggle: true,
      actions: brand.isBema
          ? [
              ForgotPasswordAction((context, email) {
                showBemaPasswordResetDialog(context, initialEmail: email ?? '');
              }),
            ]
          : const [],
      subtitleBuilder: (context, action) => signInWallTitleText(
        context,
        signInWallTitle(registering: action == AuthAction.signUp, brand: brand),
      ),
      footerBuilder: (context, action) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewPaddingOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            firebaseSignInRecoveryFooter(
              canUseAppWhileWaiting: !flavor.isProduction,
              bema: brand.isBema,
            ),
            if (showDemoBanner) const DemoSessionBanner(forceVisible: true),
            PreProdDemoAccountButton(flavor: flavor),
          ],
        ),
      ),
    );
  }
}
