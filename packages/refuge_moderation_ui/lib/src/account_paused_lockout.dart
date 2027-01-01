import 'package:flutter/material.dart';

/// Message shown to a signed-in member whose account is paused.
const String refugePausedAccountMessage = "This account can't sign in.";

/// Full-screen lockout for a signed-in member whose account is paused.
///
/// Reading and posting are both paused. The screen does not include a reason.
class RefugeAccountPausedLockout extends StatelessWidget {
  const RefugeAccountPausedLockout({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      key: const Key('account_paused_lockout'),
      padding: const .all(28),
      child: Column(
        mainAxisSize: .min,
        children: [
          Icon(Icons.pause_circle_outline_rounded, size: 40, color: theme.colorScheme.primary),
          const SizedBox(height: 16),
          Text(
            refugePausedAccountMessage,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          const Text(
            'Posts, comments, and messages from this member were removed.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, height: 1.4),
          ),
        ],
      ),
    );
  }
}
