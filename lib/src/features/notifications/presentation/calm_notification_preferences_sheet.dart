import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_notification_prefs_ui/refuge_notification_prefs_ui.dart';
import 'package:refuge4serverpod/src/core/presentation/system_insets.dart';
import 'package:refuge4serverpod/src/features/notifications/data/calm_local_notification_service.dart';
import 'package:refuge4serverpod/src/features/notifications/data/notification_permissions_service.dart';

/// Modal bottom sheet allowing members to configure unhurried digest schedules.
class CalmNotificationPreferencesSheet extends ConsumerWidget {
  const CalmNotificationPreferencesSheet({super.key});

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (context) => const SystemBottomInset(child: CalmNotificationPreferencesSheet()),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(calmNotificationPreferencesProvider);
    final notifier = ref.read(calmNotificationPreferencesProvider.notifier);

    return RefugeNotificationPreferencesSheet(
      prefs: prefs,
      onSetEnabled: notifier.setEnabled,
      onSetSchedule: notifier.setSchedule,
      onPreviewDebugNotification: () async {
        await showCalmPreviewDirectMessage(ref.read(calmLocalNotificationServiceProvider));
      },
    );
  }
}
