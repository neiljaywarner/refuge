import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:refuge_accountability_core/refuge_accountability_core.dart';

import 'accountability_theme.dart';
import 'calibration_dial.dart';

typedef CheckInSubmitCallback = FutureOr<void> Function({
  required CheckInStatus status,
  String? privateNote,
});

/// Calm goal card combining one-tap check-ins, optional local-only private note,
/// shame-free Need Grace feedback, rhythm calibration dial, and optional share.
class RefugeCheckInCard extends HookWidget {
  const RefugeCheckInCard({
    required this.goal,
    required this.latestCheckIn,
    required this.settlement,
    required this.onCheckIn,
    required this.onCalibrationSignal,
    this.onShare,
    super.key,
  });

  static const String needGraceConfirmationMessage = 'Grace logged. Fresh start tomorrow.';

  final AccountabilityGoal goal;
  final CheckIn? latestCheckIn;
  final RhythmSettlement settlement;
  final CheckInSubmitCallback onCheckIn;
  final ValueChanged<CalibrationSignal> onCalibrationSignal;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    final noteController = useTextEditingController();
    final confirmationMessage = useState<String?>(null);
    final theme = Theme.of(context);
    final lastStatusLabel = latestCheckIn?.status.partnerSafeLabel ?? 'Not yet checked in';

    Future<void> submit(CheckInStatus status) async {
      final rawNote = noteController.text.trim();
      try {
        await onCheckIn(status: status, privateNote: rawNote.isEmpty ? null : rawNote);
      } catch (_) {
        confirmationMessage.value = 'Could not save check-in. Your note is still here.';
        return;
      }
      noteController.clear();
      confirmationMessage.value = status == CheckInStatus.needGrace
          ? needGraceConfirmationMessage
          : 'Check-in saved.';
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(goal.title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _CalmBadge(
                  label: goal.visibility.label,
                  backgroundColor: RefugeAccountabilityTheme.gentleTint,
                ),
                _CalmBadge(
                  label: lastStatusLabel,
                  backgroundColor: latestCheckIn?.status == CheckInStatus.needGrace
                      ? RefugeAccountabilityTheme.graceTint
                      : RefugeAccountabilityTheme.gentleTint,
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text('One-tap check-in', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonal(
                  onPressed: () => unawaited(submit(CheckInStatus.onTrack)),
                  child: Text(CheckInStatus.onTrack.label),
                ),
                FilledButton.tonal(
                  onPressed: () => unawaited(submit(CheckInStatus.showingUp)),
                  child: Text(CheckInStatus.showingUp.label),
                ),
                OutlinedButton(
                  onPressed: () => unawaited(submit(CheckInStatus.needGrace)),
                  child: Text(CheckInStatus.needGrace.label),
                ),
              ],
            ),
            if (confirmationMessage.value != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: RefugeAccountabilityTheme.graceTint,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(confirmationMessage.value!, style: theme.textTheme.bodyMedium),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: noteController,
              maxLines: 2,
              minLines: 1,
              decoration: const InputDecoration(
                labelText: 'Private note (optional)',
                helperText: 'Stays on this device. Never shared.',
              ),
            ),
            const Divider(height: 28),
            RefugeCalibrationDial(settlement: settlement, onSignal: onCalibrationSignal),
            if (onShare != null) ...[
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(onPressed: onShare, child: const Text('Share Calm Update')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CalmBadge extends StatelessWidget {
  const _CalmBadge({required this.label, required this.backgroundColor});

  final String label;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(color: backgroundColor, borderRadius: BorderRadius.circular(999)),
    child: Text(label, style: Theme.of(context).textTheme.labelMedium),
  );
}
