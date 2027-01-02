import 'package:refuge_accountability_core/refuge_accountability_core.dart';

/// Small CLI that runs the pure-Dart accountability core in isolation.
///
/// The clock is injected so the quiet-window result is deterministic.
void main() {
  var now = DateTime.utc(2027, 1, 1, 9);
  final engine = CalibrationEngine(clock: () => now);

  final goal = AccountabilityGoal.create(title: 'Morning walk', now: now);
  final checkIn = CheckIn.create(
    goalId: goal.id,
    status: CheckInStatus.needGrace,
    privateNote: 'Private note stays off the summary',
    now: now,
  );
  final event = engine.recordSignal(
    goalId: goal.id,
    currentTier: goal.rhythm,
    signal: CalibrationSignal.more,
    occurredAt: now,
  );

  final pending = engine.settle(settledTier: goal.rhythm, events: [event], now: now);
  now = now.add(const Duration(hours: 2));
  final settled = engine.settle(settledTier: goal.rhythm, events: [event], now: now);

  // ignore: avoid_print
  print(formatPartnerSafeSummary(goal: goal, latestCheckIn: checkIn));
  // ignore: avoid_print
  print(
    'Pending settled=${pending.settledTier.label} '
    'pending=${pending.pendingTier.label} isSettled=${pending.isSettled}',
  );
  // ignore: avoid_print
  print(
    'After quiet window settled=${settled.settledTier.label} '
    'isSettled=${settled.isSettled}',
  );
}
