// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:refuge_accountability_core/refuge_accountability_core.dart';

/// Accessible calibration dial offering More, Just Right, and Less controls
/// while displaying the current rhythm and any pending quiet-window adjustment.
class RefugeCalibrationDial extends HookWidget {
  const RefugeCalibrationDial({required this.settlement, required this.onSignal, super.key});

  final RhythmSettlement settlement;
  final ValueChanged<CalibrationSignal> onSignal;

  String _formatRemaining(Duration remaining) {
    final totalMinutes = remaining.inMinutes.clamp(1, 24 * 60);
    if (totalMinutes >= 60) {
      final hours = totalMinutes ~/ 60;
      final mins = totalMinutes % 60;
      return mins == 0 ? '${hours}h' : '${hours}h ${mins}m';
    }
    return '${totalMinutes}m';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Rhythm: ${settlement.settledTier.label}', style: theme.textTheme.titleSmall),
        if (!settlement.isSettled && settlement.pendingTier != settlement.settledTier) ...[
          const SizedBox(height: 4),
          Text(
            'Adjusting to ${settlement.pendingTier.label} '
            '(settles in ${_formatRemaining(settlement.remainingQuietWindow)})',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Semantics(
              button: true,
              label: 'Less frequent rhythm',
              child: OutlinedButton(
                onPressed: () => onSignal(CalibrationSignal.less),
                child: Text(CalibrationSignal.less.label),
              ),
            ),
            Semantics(
              button: true,
              label: 'Just Right rhythm',
              child: OutlinedButton(
                onPressed: () => onSignal(CalibrationSignal.justRight),
                child: Text(CalibrationSignal.justRight.label),
              ),
            ),
            Semantics(
              button: true,
              label: 'More frequent rhythm',
              child: OutlinedButton(
                onPressed: () => onSignal(CalibrationSignal.more),
                child: Text(CalibrationSignal.more.label),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
