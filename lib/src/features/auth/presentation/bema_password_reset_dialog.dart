import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../data/auth_repository.dart';
import '../domain/auth_exception.dart';
import 'verify_email_copy.dart';

/// Confirmation after a BEMA password-reset request.
String bemaPasswordResetSentMessage(String email) =>
    'We sent a BEMA Discussion Group password reset link to ${email.trim()}.';

/// Password reset for the BEMA discussion group.
///
/// The request still goes to whichever Firebase project this build
/// initialized. The words on this screen name the group, not Belong.
Future<void> showBemaPasswordResetDialog(
  BuildContext context, {
  String initialEmail = '',
  bool canSendReset = true,
}) => showDialog<void>(
  context: context,
  builder: (dialogContext) =>
      BemaPasswordResetDialog(initialEmail: initialEmail, canSendReset: canSendReset),
);

class BemaPasswordResetDialog extends ConsumerStatefulWidget {
  const BemaPasswordResetDialog({super.key, this.initialEmail = '', this.canSendReset = true});

  final String initialEmail;

  /// False on the offline wall, where Firebase is not initialized.
  final bool canSendReset;

  @override
  ConsumerState<BemaPasswordResetDialog> createState() => _BemaPasswordResetDialogState();
}

// Legacy State kept until a HookConsumerWidget retrofit. Controller plus simple fields.
// ignore: belong_lints/prefer_hook_widget
class _BemaPasswordResetDialogState extends ConsumerState<BemaPasswordResetDialog> {
  late final TextEditingController _email = TextEditingController(text: widget.initialEmail);
  String? _error;
  String? _confirmation;
  bool _sending = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!widget.canSendReset) return;
    final email = _email.text.trim();
    if (email.isEmpty) {
      setState(() {
        _error = 'Please enter your email address.';
        _confirmation = null;
      });
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
      _confirmation = null;
    });
    try {
      await ref.read(authRepositoryProvider).sendPasswordResetEmail(email: email);
      if (!mounted) return;
      setState(() => _confirmation = bemaPasswordResetSentMessage(email));
    } catch (error) {
      if (!mounted) return;
      final authError = AuthException.fromFirebase(error);
      setState(() {
        // Same confirmation for a missing account so the dialog does not
        // reveal whether that email is registered.
        if (authError.code == 'user-not-found') {
          _confirmation = bemaPasswordResetSentMessage(email);
          _error = null;
        } else {
          _error = authError.message;
        }
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final confirmation = _confirmation;
    return AlertDialog(
      title: const Text('Reset your BEMA Discussion Group password'),
      content: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        children: [
          const Text(
            'Enter the email on your account. We send a link to choose a new password.',
            key: Key('bema_password_reset_help'),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('auth_reset_password_email_field'),
            controller: _email,
            keyboardType: .emailAddress,
            enabled: widget.canSendReset && confirmation == null,
            decoration: const InputDecoration(
              labelText: 'Email address',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          if (!widget.canSendReset) ...[
            const SizedBox(height: 12),
            const Text(
              VerifyEmailCopy.bemaPasswordResetUnavailable,
              key: Key('bema_password_reset_unavailable'),
            ),
          ],
          if (confirmation != null) ...[
            const SizedBox(height: 12),
            Text(confirmation, key: const Key('bema_password_reset_confirmation')),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, key: const Key('bema_password_reset_error')),
          ],
        ],
      ),
      actions: [
        TextButton(
          key: const Key('auth_reset_password_cancel_button'),
          onPressed: _sending ? null : () => Navigator.of(context).pop(),
          child: Text(confirmation == null && widget.canSendReset ? 'Cancel' : 'Close'),
        ),
        if (widget.canSendReset && confirmation == null)
          FilledButton(
            key: const Key('auth_send_password_reset_button'),
            onPressed: _sending ? null : _send,
            child: const Text('Send reset link'),
          ),
      ],
    );
  }
}
