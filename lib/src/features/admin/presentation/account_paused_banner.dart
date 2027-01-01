import 'package:flutter/material.dart';
import 'package:refuge_moderation_ui/refuge_moderation_ui.dart';

export 'package:refuge_moderation_ui/refuge_moderation_ui.dart' show RefugeAccountPausedLockout;

/// Full-screen lockout for a signed-in member whose account is paused.
class AccountPausedLockout extends StatelessWidget {
  const AccountPausedLockout({super.key});

  @override
  Widget build(BuildContext context) => const RefugeAccountPausedLockout();
}
