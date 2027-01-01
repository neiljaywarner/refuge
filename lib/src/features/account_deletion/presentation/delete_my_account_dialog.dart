import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_account_deletion_ui/refuge_account_deletion_ui.dart';

import '../../profile/domain/member_profile.dart';

/// Confirms a self-service soft delete. The member must type DELETE.
class DeleteMyAccountDialog extends ConsumerWidget {
  const DeleteMyAccountDialog({super.key});

  static Future<void> show(BuildContext context) => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const DeleteMyAccountDialog(),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) => RefugeDeleteMyAccountDialog(
    onConfirmDelete: () => ref.read(memberProfileProvider.notifier).deleteMyAccount(),
  );
}
