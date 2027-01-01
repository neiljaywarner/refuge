// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:refuge_accountability_ui/refuge_accountability_ui.dart';

import 'shared_calm_card.dart';

/// Read-only view of a friend's shared calm card snapshot.
///
/// Requires no sign-in or opt-in and never modifies the recipient's own goals.
class SharedCalmCardScreen extends StatelessWidget {
  const SharedCalmCardScreen({required this.result, required this.onClose, super.key});

  final SharedCalmCardParseResult result;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Shared Calm Card')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: switch (result) {
                SharedCalmCardOk(:final card) => Card(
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
                            'Read-only snapshot',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: RefugeAccountabilityTheme.calmSage,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(card.goalTitle, style: theme.textTheme.headlineSmall),
                        const SizedBox(height: 16),
                        Text('Last status', style: theme.textTheme.labelMedium),
                        const SizedBox(height: 4),
                        Text(card.statusLabel, style: theme.textTheme.titleMedium),
                        const SizedBox(height: 12),
                        Text('Current rhythm', style: theme.textTheme.labelMedium),
                        const SizedBox(height: 4),
                        Text(card.rhythmLabel, style: theme.textTheme.titleMedium),
                        const SizedBox(height: 20),
                        Text(
                          'This is a static, read-only snapshot shared by a friend. '
                          'It does not update automatically and does not change your own goals.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton(
                            onPressed: onClose,
                            child: const Text('Open My Goals'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SharedCalmCardError(:final message) => Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Could not open calm card', style: theme.textTheme.titleLarge),
                        const SizedBox(height: 12),
                        Text(message, style: theme.textTheme.bodyLarge),
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: onClose,
                            child: const Text('Back to Calm Goals'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              },
            ),
          ),
        ),
      ),
    );
  }
}
