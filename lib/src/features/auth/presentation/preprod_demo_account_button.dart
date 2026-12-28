import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import '../../../core/config/app_flavor.dart';
import '../domain/preprod_demo_account.dart';

/// Signs in with the demo account's email and password.
typedef PreProdDemoSignIn = Future<void> Function(
  String email,
  String password,
);

Future<void> _firebaseDemoSignIn(String email, String password) async {
  await fb_auth.FirebaseAuth.instance.signInWithEmailAndPassword(
    email: email,
    password: password,
  );
}

/// 1-click "Try Pre-Prod Demo Account" button for the pre-prod sign-in screen.
///
/// Renders nothing unless [PreProdDemoAccountConfig.enabledFor] allows it, which
/// is never the case for the production flavor.
class PreProdDemoAccountButton extends HookWidget {
  const PreProdDemoAccountButton({
    super.key,
    required this.flavor,
    this.config = preProdDemoAccountConfig,
    this.signIn = _firebaseDemoSignIn,
  });

  final AppFlavor flavor;
  final PreProdDemoAccountConfig config;
  final PreProdDemoSignIn signIn;

  @override
  Widget build(BuildContext context) {
    final busy = useState(false);
    final failed = useState(false);
    if (!config.enabledFor(flavor)) return const SizedBox.shrink();

    Future<void> onPressed() async {
      busy.value = true;
      failed.value = false;
      try {
        await signIn(config.email.trim(), config.password);
      } on Exception catch (_) {
        if (context.mounted) failed.value = true;
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          OutlinedButton.icon(
            key: const Key('preprod_demo_account_button'),
            onPressed: busy.value ? null : onPressed,
            icon: const Icon(Icons.play_circle_outline),
            label: const Text('Try Pre-Prod Demo Account'),
          ),
          const SizedBox(height: 4),
          const Text(
            'Signs in to a disposable pre-prod test account for trying the pre-prod site.',
            textAlign: TextAlign.center,
          ),
          if (failed.value)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'The demo account could not sign in right now. Please try again in a moment.',
                key: const Key('preprod_demo_account_error'),
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }
}
