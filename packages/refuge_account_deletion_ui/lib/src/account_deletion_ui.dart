import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

/// Calm copy and errors for self-service account deletion.
abstract final class AccountDeletionMessages {
  static const confirmationPhrase = 'DELETE';

  static const confirmationRequired = 'Type DELETE to confirm you want to delete your account.';

  static const notSignedIn = 'Sign in before deleting your account.';

  static const alreadyDeleted = 'This account is already deleted.';

  static const backendFailed =
      'We could not delete your account. You are still signed in. Please try again.';

  static const signInBlocked =
      'This account was deleted. Sign-in is turned off. Your posts are still here.';

  static const restorePhrase = 'RESTORE';

  static const restoreConfirmationRequired = 'Type RESTORE to come back to this account.';

  static const nothingToRestore = 'This account is not deleted.';

  static const deleteExplanation =
      'This turns off sign-in and hides you from the member list. '
      'Your posts stay. This is not a full erase. '
      'Only you can come back later, by signing in and typing RESTORE. '
      'Permanent deletion is a later decision.';

  static const returnExplanation =
      'You deleted this account. Your posts are still here. '
      'Only you can come back, by typing RESTORE. '
      'An organizer cannot turn this back on for you.';
}

/// Failure while a member deletes their own account.
class AccountDeletionException implements Exception {
  const AccountDeletionException({
    required this.code,
    required this.message,
    this.backend,
    this.cause,
  });

  final String code;
  final String message;
  final String? backend;
  final Object? cause;

  @override
  String toString() => message;
}

/// A single backend could not record the soft delete.
class AccountDeletionSinkException implements Exception {
  const AccountDeletionSinkException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Confirms a self-service soft delete. The member must type DELETE.
class RefugeDeleteMyAccountDialog extends HookWidget {
  const RefugeDeleteMyAccountDialog({super.key, required this.onConfirmDelete});

  final Future<void> Function() onConfirmDelete;

  @override
  Widget build(BuildContext context) {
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
        await onConfirmDelete();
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

    return AlertDialog(
      title: const Text('Delete my account'),
      content: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        children: [
          const Text(AccountDeletionMessages.deleteExplanation),
          const SizedBox(height: 12),
          TextField(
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
        TextButton(
          key: const Key('delete_my_account_cancel_button'),
          onPressed: submitting.value ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('delete_my_account_submit_button'),
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
            foregroundColor: Theme.of(context).colorScheme.onError,
          ),
          onPressed: submitting.value ? null : submit,
          child: const Text('Delete account'),
        ),
      ],
    );
  }
}

/// Shown after the same member proves they still hold the password.
///
/// An organizer does not get this control. Typing [AccountDeletionMessages.restorePhrase]
/// is the member's own choice to come back. See discussion #590.
class ReturnAfterDeletePanel extends HookWidget {
  const ReturnAfterDeletePanel({super.key, required this.onRestore, required this.onStayDeleted});

  final Future<void> Function() onRestore;
  final Future<void> Function() onStayDeleted;

  @override
  Widget build(BuildContext context) {
    final phrase = useTextEditingController();
    final errorText = useState<String?>(null);
    final submitting = useState(false);

    Future<void> submit() async {
      if (phrase.text.trim() != AccountDeletionMessages.restorePhrase) {
        errorText.value = AccountDeletionMessages.restoreConfirmationRequired;
        return;
      }
      submitting.value = true;
      errorText.value = null;
      try {
        await onRestore();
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

    return Padding(
      padding: const .all(24),
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        children: [
          const Text(
            AccountDeletionMessages.returnExplanation,
            key: Key('return_after_delete_explanation'),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('return_after_delete_field'),
            controller: phrase,
            enabled: !submitting.value,
            decoration: const InputDecoration(
              labelText: 'Type RESTORE to come back',
              border: OutlineInputBorder(),
            ),
            textCapitalization: TextCapitalization.characters,
            autocorrect: false,
          ),
          if (errorText.value != null) ...[
            const SizedBox(height: 8),
            Text(
              errorText.value!,
              key: const Key('return_after_delete_error_text'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton(
            key: const Key('return_after_delete_submit_button'),
            onPressed: submitting.value ? null : submit,
            child: const Text('Come back'),
          ),
          TextButton(
            key: const Key('return_after_delete_stay_deleted_button'),
            onPressed: submitting.value ? null : onStayDeleted,
            child: const Text('Stay deleted'),
          ),
        ],
      ),
    );
  }
}

/// Calm explanation shown when a deleted account tries to sign in again.
class SoftDeleteSignInNotice extends StatelessWidget {
  const SoftDeleteSignInNotice({super.key, required this.message});

  final String? message;

  @override
  Widget build(BuildContext context) {
    final text = message;
    if (text == null || text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const .only(bottom: 12),
      child: Text(
        text,
        key: const Key('soft_delete_sign_in_blocked'),
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    );
  }
}
