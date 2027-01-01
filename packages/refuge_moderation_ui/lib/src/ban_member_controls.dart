import 'package:flutter/material.dart';

/// "Admin View" badge shown on another member's profile to an admin.
class RefugeAdminModeBadge extends StatelessWidget {
  const RefugeAdminModeBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('admin_mode_badge'),
    padding: const .symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: Colors.purple.withValues(alpha: 0.12),
      borderRadius: .circular(4),
      border: Border.all(color: Colors.purple.withValues(alpha: 0.3)),
    ),
    child: const Row(
      mainAxisSize: .min,
      children: [
        Icon(Icons.shield_rounded, size: 10, color: Colors.purple),
        SizedBox(width: 3),
        Text(
          'Admin View',
          style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Colors.purple),
        ),
      ],
    ),
  );
}

/// Admin-only action that starts the Circle Ban confirmation.
class RefugeBanMemberButton extends StatelessWidget {
  const RefugeBanMemberButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    key: const Key('admin_ban_member_button'),
    icon: const Icon(Icons.block_rounded, size: 16, color: Colors.redAccent),
    label: const Text(
      'Ban Member',
      style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold),
    ),
    onPressed: onPressed,
  );
}

/// Asks the admin to confirm a Circle Ban. Returns true only for Confirm Ban.
Future<bool> showRefugeBanMemberDialog(BuildContext context, {required String memberName}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.gavel_rounded, color: Colors.redAccent, size: 22),
          SizedBox(width: 8),
          Text('Ban Member', style: TextStyle(fontSize: 16)),
        ],
      ),
      content: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        children: [
          Text(
            'Ban $memberName?\n\n'
            'Their posts, comments, and messages are removed. '
            "This account can't sign in. "
            'This does not block an IP address, and it cannot be undone from the app.',
            style: const TextStyle(fontSize: 13, height: 1.4),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const Key('cancel_ban_button'),
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('confirm_ban_button'),
          style: FilledButton.styleFrom(
            backgroundColor: Colors.redAccent,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Confirm Ban'),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// Banner shown on the profile of a banned member.
class RefugeBannedMemberBanner extends StatelessWidget {
  const RefugeBannedMemberBanner({super.key});

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('banned_member_banner'),
    padding: const .symmetric(horizontal: 10, vertical: 8),
    margin: const .only(bottom: 12),
    decoration: BoxDecoration(
      color: Colors.red.withValues(alpha: 0.1),
      borderRadius: .circular(8),
      border: Border.all(color: Colors.redAccent.withValues(alpha: 0.4)),
    ),
    child: Row(
      children: [
        const Icon(Icons.block_rounded, size: 16, color: Colors.redAccent),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            "This member is banned. Their posts, comments, and messages were removed, and this account can't sign in.",
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: Colors.red[800] ?? Colors.redAccent,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Note that a ban cannot be undone from the app.
class RefugeBanPermanentNote extends StatelessWidget {
  const RefugeBanPermanentNote({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
    padding: .only(right: 8),
    child: Text(
      'Ban stays. Deleted writing is not restored.',
      key: Key('admin_ban_permanent_note'),
      style: TextStyle(fontSize: 12),
    ),
  );
}

/// Retries removing a banned member's posts and messages.
class RefugeRetryEraseButton extends StatelessWidget {
  const RefugeRetryEraseButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    key: const Key('admin_retry_erase_button'),
    onPressed: onPressed,
    child: const Text('Retry removing their posts and messages'),
  );
}
