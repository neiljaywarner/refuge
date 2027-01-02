import 'package:refuge_accountability_core/refuge_accountability_core.dart';
import 'package:test/test.dart';

/// Sociable coverage: real goal, check-in, and calibration collaborators.
/// Only the clock is injected.
void main() {
  test('goal, grace check-in, and rhythm settlement work together', () {
    var now = DateTime.utc(2027, 1, 1, 10);
    final engine = CalibrationEngine(clock: () => now);
    final goal = AccountabilityGoal.create(
      title: 'Evening stretch',
      visibility: GoalVisibility.withFriend,
      now: now,
    );

    expect(goal.rhythm, RhythmTier.gentle);
    final grace = CheckIn.create(
      goalId: goal.id,
      status: CheckInStatus.needGrace,
      privateNote: 'Needed a quieter day',
      now: now,
    );
    final more = engine.recordSignal(
      goalId: goal.id,
      currentTier: goal.rhythm,
      signal: CalibrationSignal.more,
      occurredAt: now,
    );

    final duringWindow = engine.settle(
      settledTier: goal.rhythm,
      events: [more],
      now: now.add(const Duration(minutes: 30)),
    );
    expect(duringWindow.isSettled, isFalse);
    expect(duringWindow.settledTier, RhythmTier.gentle);
    expect(duringWindow.pendingTier, RhythmTier.steady);

    final summary = formatPartnerSafeSummary(
      goal: goal,
      latestCheckIn: grace,
      settledRhythm: duringWindow.settledTier,
    );
    expect(summary, contains('Evening stretch'));
    expect(summary, contains('Status: Need Grace'));
    expect(summary, contains('Rhythm: Gentle (1x/wk)'));
    expect(summary, isNot(contains('Needed a quieter day')));
    expect(summary, isNot(contains(goal.id)));

    now = now.add(const Duration(hours: 2));
    final afterWindow = engine.settle(settledTier: goal.rhythm, events: [more], now: now);
    expect(afterWindow.isSettled, isTrue);
    expect(afterWindow.settledTier, RhythmTier.steady);
  });
}
