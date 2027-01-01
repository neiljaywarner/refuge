import 'dart:math';

import 'models.dart';
import 'rhythm_tier.dart';

typedef AccountabilityClock = DateTime Function();

/// Pure calibration engine that steps rhythm tiers and settles shared rhythm
/// changes after a configurable quiet window (default 2 hours).
class CalibrationEngine {
  CalibrationEngine({AccountabilityClock? clock, this.quietWindow = defaultQuietWindow})
    : _clock = clock ?? (() => DateTime.now().toUtc()) {
    if (quietWindow.isNegative) {
      throw ArgumentError.value(quietWindow, 'quietWindow', 'Quiet window must not be negative.');
    }
  }

  static const Duration defaultQuietWindow = Duration(hours: 2);

  final AccountabilityClock _clock;
  final Duration quietWindow;

  /// Steps one tier up or down, clamping cleanly at both ends without throwing.
  RhythmTier step(RhythmTier current, CalibrationSignal signal) => switch (signal) {
    CalibrationSignal.more =>
      current.index < RhythmTier.values.length - 1
          ? RhythmTier.values[current.index + 1]
          : RhythmTier.firm,
    CalibrationSignal.less =>
      current.index > 0 ? RhythmTier.values[current.index - 1] : RhythmTier.paused,
    CalibrationSignal.justRight => current,
  };

  /// Records a raw local calibration signal and its resulting tier.
  CalibrationEvent recordSignal({
    required String goalId,
    required RhythmTier currentTier,
    required CalibrationSignal signal,
    DateTime? occurredAt,
    String? id,
    Random? random,
  }) {
    final resultingTier = step(currentTier, signal);
    return CalibrationEvent.create(
      goalId: goalId,
      signal: signal,
      previousTier: currentTier,
      resultingTier: resultingTier,
      occurredAt: (occurredAt ?? _clock()).toUtc(),
      id: id,
      random: random,
    );
  }

  /// Evaluates pending calibration events against the quiet window.
  ///
  /// Shared rhythm settles to the tentative tier only once [quietWindow] has
  /// elapsed since the latest event. Before that, [settledTier] stays unchanged
  /// while [pendingTier] exposes the in-flight target tier.
  RhythmSettlement settle({
    required RhythmTier settledTier,
    required List<CalibrationEvent> events,
    DateTime? now,
    Duration? quietWindow,
  }) {
    final effectiveWindow = quietWindow ?? this.quietWindow;
    if (effectiveWindow.isNegative) {
      throw ArgumentError.value(
        effectiveWindow,
        'quietWindow',
        'Quiet window must not be negative.',
      );
    }
    if (events.isEmpty) {
      return RhythmSettlement(
        settledTier: settledTier,
        pendingTier: settledTier,
        isSettled: true,
        remainingQuietWindow: Duration.zero,
      );
    }

    final sorted = List<CalibrationEvent>.of(events)
      ..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));

    var tentativeTier = settledTier;
    for (final event in sorted) {
      tentativeTier = step(tentativeTier, event.signal);
    }

    final currentNow = (now ?? _clock()).toUtc();
    final latestAt = sorted.last.occurredAt.toUtc();
    final elapsed = currentNow.difference(latestAt);

    if (elapsed >= effectiveWindow) {
      return RhythmSettlement(
        settledTier: tentativeTier,
        pendingTier: tentativeTier,
        isSettled: true,
        remainingQuietWindow: Duration.zero,
      );
    }

    final clampedElapsed = elapsed.isNegative ? Duration.zero : elapsed;
    return RhythmSettlement(
      settledTier: settledTier,
      pendingTier: tentativeTier,
      isSettled: false,
      remainingQuietWindow: effectiveWindow - clampedElapsed,
    );
  }
}

/// Formats a strictly allowlisted partner-safe summary containing ONLY:
/// - goal title
/// - last status ('Checked In', 'Need Grace', or 'Not yet checked in')
/// - rhythm label
///
/// Private notes, raw calibration signals, internal IDs, and raw status names
/// are never included.
String formatPartnerSafeSummary({
  required AccountabilityGoal goal,
  CheckIn? latestCheckIn,
  RhythmTier? settledRhythm,
}) {
  final statusLabel = latestCheckIn?.status.partnerSafeLabel ?? 'Not yet checked in';
  final rhythmLabel = (settledRhythm ?? goal.rhythm).label;
  return '${goal.title}\nStatus: $statusLabel\nRhythm: $rhythmLabel';
}
