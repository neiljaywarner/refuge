import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import '../../../core/config/app_flavor.dart';
import '../../../core/sync/feature_votes_powersync_bootstrap.dart';
import '../data/preprod_demo_token_client.dart';
import '../domain/preprod_demo_account.dart';

/// Starts a pre-prod demo session.
typedef PreProdDemoSignIn = Future<void> Function();

/// Asks the pre-prod gateway for a demo token and stores the session in memory.
Future<void> requestPreProdDemoSession(AppFlavor flavor) async {
  final endpoints = resolveFeatureVotesSyncEndpointConfig(flavor: flavor);
  if (endpoints == null) {
    throw const PreProdDemoTokenException(503, 'No pre-prod gateway is configured');
  }
  final client = PreProdDemoTokenClient(gatewayBaseUrl: endpoints.gatewayBaseUrl);
  try {
    final session = await client.fetchSession();
    // A member who signed in with Firebase while this request was pending keeps
    // that identity, so the gate and PowerSync do not disagree.
    if (_firebaseMemberSignedIn()) return;
    preProdDemoSessionStore.start(session);
  } finally {
    client.close();
  }
}

bool _firebaseMemberSignedIn() {
  try {
    return Firebase.apps.isNotEmpty && FirebaseAuth.instance.currentUser != null;
  } catch (_) {
    return false;
  }
}

/// 1-click "Try Pre-Prod Demo Account" button for the pre-prod sign-in screen.
///
/// Renders nothing unless [PreProdDemoAccountConfig.enabledFor] allows it, which
/// is never the case for the production flavor. Uses no Firebase account.
class PreProdDemoAccountButton extends HookWidget {
  const PreProdDemoAccountButton({
    super.key,
    required this.flavor,
    this.config = preProdDemoAccountConfig,
    this.signIn,
  });

  final AppFlavor flavor;
  final PreProdDemoAccountConfig config;
  final PreProdDemoSignIn? signIn;

  @override
  Widget build(BuildContext context) {
    final busy = useState(false);
    final failed = useState(false);
    if (!config.enabledFor(flavor)) return const SizedBox.shrink();

    Future<void> onPressed() async {
      busy.value = true;
      failed.value = false;
      try {
        await (signIn ?? () => requestPreProdDemoSession(flavor))();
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
            'Opens a disposable pre-prod demo session with sample content only.',
            textAlign: TextAlign.center,
          ),
          if (failed.value)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'The demo session could not start right now. Please try again in a moment.',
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
