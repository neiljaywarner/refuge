import 'package:flutter/material.dart';

/// Confirms taking down a reflection the signed-in member wrote.
class DeleteOwnReflectionDialog extends StatelessWidget {
  const DeleteOwnReflectionDialog({super.key});

  static Future<bool> show(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const DeleteOwnReflectionDialog(),
    );
    return confirmed ?? false;
  }

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'delete_own_reflection_dialog',
    namesRoute: true,
    label: 'Delete this reflection',
    child: AlertDialog(
      title: const Text('Delete this reflection?'),
      content: const Text(
        'This removes your reflection from the feed. You can share a new thought later.',
      ),
      actions: [
        Semantics(
          identifier: 'delete_own_reflection_cancel_button',
          button: true,
          label: 'Cancel',
          hint: 'Keeps this reflection and closes the dialog',
          child: TextButton(
            key: const Key('delete_own_reflection_cancel_button'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
        ),
        Semantics(
          identifier: 'delete_own_reflection_confirm_button',
          button: true,
          label: 'Delete',
          hint: 'Removes this reflection from the feed',
          child: FilledButton(
            key: const Key('delete_own_reflection_confirm_button'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ),
      ],
    ),
  );
}

/// True when [authorId] / [authorName] belong to the current member.
bool isOwnReflection({
  required String? postAuthorId,
  required String postAuthorName,
  required bool isSignedIn,
  required String currentUserId,
  required String currentDisplayName,
}) {
  final uid = currentUserId.trim();
  final postUid = postAuthorId?.trim() ?? '';
  if (isSignedIn && uid.isNotEmpty && uid != 'guest') {
    return postUid.isNotEmpty && postUid == uid;
  }
  if (postUid.isNotEmpty && postUid != 'guest') return false;
  return postAuthorName.trim() == currentDisplayName.trim();
}
