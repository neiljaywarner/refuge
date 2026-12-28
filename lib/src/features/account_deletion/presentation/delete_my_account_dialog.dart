import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../profile/domain/member_profile.dart';
import '../domain/account_deletion_exception.dart';

/// Confirms a self-service soft delete. The member must type DELETE.
class DeleteMyAccountDialog extends HookConsumerWidget {
  const DeleteMyAccountDialog({super.key});

  static Future<void> show(BuildContext context) => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const DeleteMyAccountDialog(),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phrase = useTextEditingController();
    final errorText = useState<String?>(null);
    final submitting = useState(false);

    Future<void> submit() async {
      if (phrase.text.trim() != AccountDeletionMessages.confirmationPhrase) {
        errorText.value = AccountDeletionMessages.confirmationRequired;
        return;
      }
      submitting.value = true;
      errorText.value = null;
      try {
        await ref.read(memberProfileProvider.notifier).deleteMyAccount();
        if (!context.mounted) return;
        final navigator = Navigator.of(context);
        if (navigator.canPop()) navigator.pop();
        if (navigator.canPop()) navigator.pop();
      } on AccountDeletionException catch (error) {
        if (!context.mounted) return;
        errorText.value = error.message;
        submitting.value = false;
      } catch (_) {
        if (!context.mounted) return;
        errorText.value = AccountDeletionMessages.backendFailed;
        submitting.value = false;
      }
    }

    return Semantics(
      identifier: 'delete_my_account_dialog',
      namesRoute: true,
      label: 'Delete my account',
      child: AlertDialog(
        title: const Text('Delete my account'),
        content: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .start,
          children: [
            const Text(AccountDeletionMessages.deleteExplanation),
            const SizedBox(height: 12),
            Semantics(
              identifier: 'delete_my_account_confirm_field',
              label: 'Type DELETE to confirm',
              hint: 'Type DELETE only if you intend to turn off sign-in',
              child: TextField(
                key: const Key('delete_my_account_confirm_field'),
                controller: phrase,
                enabled: !submitting.value,
                decoration: const InputDecoration(
                  labelText: 'Type DELETE to confirm',
                  border: OutlineInputBorder(),
                ),
                textCapitalization: TextCapitalization.characters,
                autocorrect: false,
              ),
            ),
            if (errorText.value != null) ...[
              const SizedBox(height: 8),
              Text(
                errorText.value!,
                key: const Key('delete_my_account_error_text'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
        actions: [
          MergeSemantics(
            child: Semantics(
              identifier: 'delete_my_account_cancel_button',
              button: true,
              hint: 'Cancels account deletion and returns to your profile',
              child: TextButton(
                key: const Key('delete_my_account_cancel_button'),
                onPressed: submitting.value ? null : () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
            ),
          ),
          MergeSemantics(
            child: Semantics(
              identifier: 'delete_my_account_submit_button',
              button: true,
              hint: 'Deletes the account only after DELETE is typed',
              child: FilledButton(
                key: const Key('delete_my_account_submit_button'),
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                  foregroundColor: Theme.of(context).colorScheme.onError,
                ),
                onPressed: submitting.value ? null : submit,
                child: const Text('Delete account'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
