// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:refuge_accountability_core/refuge_accountability_core.dart';

typedef GoalCreateCallback = void Function({
  required String title,
  required RhythmTier rhythm,
  required GoalVisibility visibility,
});

/// Callback-driven goal creation form.
///
/// Requires only a non-blank title and defaults to [RhythmTier.gentle] and
/// [GoalVisibility.solo]. Only [GoalVisibility.solo] and
/// [GoalVisibility.withFriend] are offered.
class RefugeGoalCreateForm extends HookWidget {
  const RefugeGoalCreateForm({required this.onCreate, super.key});

  final GoalCreateCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final titleController = useTextEditingController();
    final visibility = useState(GoalVisibility.solo);
    final errorMessage = useState<String?>(null);
    final theme = Theme.of(context);

    void handleSubmit() {
      final trimmed = titleController.text.trim();
      if (trimmed.isEmpty) {
        errorMessage.value = 'Please enter a goal title.';
        return;
      }
      errorMessage.value = null;
      onCreate(title: trimmed, rhythm: RhythmTier.gentle, visibility: visibility.value);
      titleController.clear();
      visibility.value = GoalVisibility.solo;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Add a calm goal', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            TextField(
              controller: titleController,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => handleSubmit(),
              decoration: InputDecoration(
                labelText: 'Goal title',
                hintText: 'e.g. Take a quiet 15-minute walk',
                errorText: errorMessage.value,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Starts at ${RhythmTier.gentle.label}',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Text('Visibility', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final option in GoalVisibility.values)
                  ChoiceChip(
                    label: Text(option.label),
                    selected: visibility.value == option,
                    onSelected: (_) => visibility.value = option,
                  ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(onPressed: handleSubmit, child: const Text('Add Goal')),
            ),
          ],
        ),
      ),
    );
  }
}
