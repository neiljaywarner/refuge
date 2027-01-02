import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import 'refuge_profile_edit_form.dart';

/// Calm, skippable prompt for a display name on first visit.
class RefugeWelcomeCard extends HookWidget {
  const RefugeWelcomeCard({
    super.key,
    required this.affiliation,
    required this.onSave,
    required this.onSkip,
    this.greeting = 'How should we greet you?',
    this.description = 'You can change this anytime in your profile.',
    this.saveLabel = 'Save & continue',
    this.email = '',
  });

  final RefugeAffiliationConfig affiliation;

  /// Receives a non-empty name. [affiliation] is null when left blank.
  final void Function(String name, String? affiliation) onSave;
  final VoidCallback onSkip;
  final String greeting;
  final String description;
  final String saveLabel;
  final String email;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final nameController = useTextEditingController();
    final affiliationController = useTextEditingController();
    final validationError = useState<String?>(null);
    final busy = useState(false);
    final options = [...affiliation.options, affiliation.nonMemberOption];

    void finish(VoidCallback action) {
      if (busy.value) return;
      busy.value = true;
      try {
        action();
      } finally {
        // A host that stays on this card, including after a failed save, can try again.
        if (context.mounted) busy.value = false;
      }
    }

    void skip() => finish(onSkip);

    void save() {
      if (busy.value) return;
      final name = nameController.text.trim();
      if (name.isEmpty) {
        validationError.value = 'Add a first name or display name, or tap Skip for now.';
        return;
      }
      final chosen = affiliationController.text.trim();
      if (affiliation.enabled && chosen.isEmpty) {
        validationError.value = affiliation.requiredError;
        return;
      }
      finish(() => onSave(name, chosen.isEmpty ? null : chosen));
    }

    return Scaffold(
      key: const Key('first_visit_welcome_screen'),
      appBar: AppBar(title: const Text('Welcome'), centerTitle: true),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const .all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: .min,
                crossAxisAlignment: .stretch,
                children: [
                  Text(greeting, style: theme.textTheme.titleMedium, textAlign: .center),
                  const SizedBox(height: 8),
                  Text(description, style: theme.textTheme.bodySmall, textAlign: .center),
                  if (validationError.value != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      validationError.value!,
                      key: const Key('first_visit_validation_error'),
                      style: TextStyle(color: theme.colorScheme.error),
                      textAlign: .center,
                    ),
                  ],
                  const SizedBox(height: 20),
                  TextField(
                    key: const Key('first_visit_display_name_field'),
                    controller: nameController,
                    textCapitalization: .words,
                    decoration: const InputDecoration(
                      labelText: 'Display name / first name',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  if (affiliation.enabled) ...[
                    const SizedBox(height: 16),
                    Text(
                      affiliation.prompt,
                      style: const TextStyle(fontSize: 12, fontWeight: .bold),
                    ),
                    const SizedBox(height: 6),
                    TextFormField(
                      key: const Key('first_visit_church_affiliation_field'),
                      controller: affiliationController,
                      readOnly: true,
                      onTap: () async {
                        final selected = await showModalBottomSheet<String>(
                          context: context,
                          builder: (ctx) => SafeArea(
                            child: ListView(
                              shrinkWrap: true,
                              children: [
                                for (final option in options)
                                  ListTile(
                                    title: Text(option, style: const TextStyle(fontSize: 14)),
                                    onTap: () => Navigator.pop(ctx, option),
                                  ),
                              ],
                            ),
                          ),
                        );
                        if (selected != null) {
                          affiliationController.text = selected;
                          validationError.value = null;
                        }
                      },
                      decoration: const InputDecoration(
                        isDense: true,
                        border: OutlineInputBorder(),
                        hintText: 'Tap to choose congregation (optional on Skip)',
                        suffixIcon: Icon(Icons.arrow_drop_down),
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton(
                    key: const Key('first_visit_save_button'),
                    onPressed: busy.value ? null : save,
                    child: Text(saveLabel),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    key: const Key('first_visit_skip_button'),
                    onPressed: busy.value ? null : skip,
                    child: const Text('Skip for now'),
                  ),
                  if (email.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(
                      'Signed in as $email',
                      textAlign: .center,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
