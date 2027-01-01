// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import 'accountability_theme.dart';

/// First-run opt-in screen that keeps the Accountability module off until the
/// user explicitly chooses to enable it.
class RefugeAccountabilityOptInScreen extends HookWidget {
  const RefugeAccountabilityOptInScreen({required this.onEnable, super.key});

  final VoidCallback onEnable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: RefugeAccountabilityTheme.gentleTint,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'Optional • Local-only',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: RefugeAccountabilityTheme.calmSage,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text('Calm New Year Goals', style: theme.textTheme.headlineSmall),
                      const SizedBox(height: 12),
                      Text(
                        'Keep a quiet rhythm for the habits that matter to you. '
                        'No streaks, no leaderboards, and no red overdue badges.',
                        style: theme.textTheme.bodyLarge,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Everything stays on this device. Private notes are never shared, '
                        'and you only share a calm summary when you choose to.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 24),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: onEnable,
                          child: const Text('Enable Accountability'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
