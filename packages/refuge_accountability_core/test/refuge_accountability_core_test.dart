import 'dart:math';

import 'package:refuge_accountability_core/refuge_accountability_core.dart';
import 'package:test/test.dart';

void main() {
  group('RhythmTier', () {
    test('exposes exact calm labels for all four tiers', () {
      expect(RhythmTier.paused.label, 'Paused');
      expect(RhythmTier.gentle.label, 'Gentle (1x/wk)');
      expect(RhythmTier.steady.label, 'Steady (3x/wk)');
      expect(RhythmTier.firm.label, 'Firm (Daily)');
    });
  });

  group('UuidV7', () {
    test('generates valid RFC 9562 UUIDv7 strings that sort chronologically', () {
      final t1 = DateTime.utc(2027, 1, 1, 8);
      final t2 = DateTime.utc(2027, 1, 1, 8, 0, 1);
      final id1 = UuidV7.generate(now: t1, random: Random(1));
      final id2 = UuidV7.generate(now: t2, random: Random(1));

      expect(UuidV7.isValid(id1), isTrue);
      expect(UuidV7.isValid(id2), isTrue);
      expect(id1.split('-')[2].startsWith('7'), isTrue);
      expect(RegExp(r'^[89ab]').hasMatch(id1.split('-')[3]), isTrue);
      expect(id1.compareTo(id2), lessThan(0));
    });

    test('rejects invalid UUID strings', () {
      expect(UuidV7.isValid(''), isFalse);
      expect(UuidV7.isValid('not-a-uuid'), isFalse);
      // UUIDv4 version nibble (4 instead of 7)
      expect(UuidV7.isValid('550e8400-e29b-41d4-a716-446655440000'), isFalse);
      // Bad variant nibble (0 instead of 8/9/a/b)
      expect(UuidV7.isValid('019421c0-0000-7000-0000-000000000000'), isFalse);
    });
  });

  group('AccountabilityGoal and CheckIn models', () {
    test('defaults to Gentle rhythm, Solo visibility, and UUIDv7 id', () {
      final now = DateTime.utc(2027, 1, 1, 9);
      final goal = AccountabilityGoal.create(title: '  Morning walk  ', now: now);

      expect(UuidV7.isValid(goal.id), isTrue);
      expect(goal.title, 'Morning walk');
      expect(goal.rhythm, RhythmTier.gentle);
      expect(goal.visibility, GoalVisibility.solo);
      expect(goal.archived, isFalse);
      expect(goal.createdAt, now);
    });

    test('rejects blank goal titles', () {
      expect(() => AccountabilityGoal.create(title: ''), throwsArgumentError);
      expect(() => AccountabilityGoal.create(title: '   \t\n '), throwsArgumentError);
    });

    test('creates CheckIn with UUIDv7 id and normalized optional privateNote', () {
      final goal = AccountabilityGoal.create(title: 'Read 10 pages');
      final checkIn = CheckIn.create(
        goalId: goal.id,
        status: CheckInStatus.needGrace,
        privateNote: '  Rough sleep last night  ',
      );
      final blankNoteCheckIn = CheckIn.create(
        goalId: goal.id,
        status: CheckInStatus.showingUp,
        privateNote: '   ',
      );

      expect(UuidV7.isValid(checkIn.id), isTrue);
      expect(checkIn.privateNote, 'Rough sleep last night');
      expect(blankNoteCheckIn.privateNote, isNull);
    });
  });

  group('CalibrationEngine.step', () {
    final engine = CalibrationEngine();

    test('steps one tier up across all tiers and clamps at firm without throwing', () {
      expect(engine.step(RhythmTier.paused, CalibrationSignal.more), RhythmTier.gentle);
      expect(engine.step(RhythmTier.gentle, CalibrationSignal.more), RhythmTier.steady);
      expect(engine.step(RhythmTier.steady, CalibrationSignal.more), RhythmTier.firm);
      expect(engine.step(RhythmTier.firm, CalibrationSignal.more), RhythmTier.firm);
    });

    test('steps one tier down across all tiers and clamps at paused without throwing', () {
      expect(engine.step(RhythmTier.firm, CalibrationSignal.less), RhythmTier.steady);
      expect(engine.step(RhythmTier.steady, CalibrationSignal.less), RhythmTier.gentle);
      expect(engine.step(RhythmTier.gentle, CalibrationSignal.less), RhythmTier.paused);
      expect(engine.step(RhythmTier.paused, CalibrationSignal.less), RhythmTier.paused);
    });

    test('keeps every tier unchanged on justRight', () {
      for (final tier in RhythmTier.values) {
        expect(engine.step(tier, CalibrationSignal.justRight), tier);
      }
    });
  });

  group('CalibrationEngine.settle quiet window', () {
    test('returns immediately settled when there are no pending events', () {
      final now = DateTime.utc(2027, 1, 1, 10);
      final engine = CalibrationEngine(clock: () => now);

      final result = engine.settle(settledTier: RhythmTier.gentle, events: const []);
      expect(result.settledTier, RhythmTier.gentle);
      expect(result.pendingTier, RhythmTier.gentle);
      expect(result.isSettled, isTrue);
      expect(result.remainingQuietWindow, Duration.zero);
    });

    test('holds previous settledTier until the default 2-hour quiet window elapses', () {
      var currentTime = DateTime.utc(2027, 1, 1, 10);
      final engine = CalibrationEngine(clock: () => currentTime);
      final goal = AccountabilityGoal.create(title: 'Stretch daily', now: currentTime);

      final event = engine.recordSignal(
        goalId: goal.id,
        currentTier: RhythmTier.gentle,
        signal: CalibrationSignal.more,
      );

      // 1 hour 59 minutes later: still pending
      currentTime = DateTime.utc(2027, 1, 1, 11, 59);
      final pending = engine.settle(settledTier: RhythmTier.gentle, events: [event]);
      expect(pending.isSettled, isFalse);
      expect(pending.settledTier, RhythmTier.gentle);
      expect(pending.pendingTier, RhythmTier.steady);
      expect(pending.remainingQuietWindow, const Duration(minutes: 1));

      // Exactly 2 hours later: settled
      currentTime = DateTime.utc(2027, 1, 1, 12);
      final settled = engine.settle(settledTier: RhythmTier.gentle, events: [event]);
      expect(settled.isSettled, isTrue);
      expect(settled.settledTier, RhythmTier.steady);
      expect(settled.pendingTier, RhythmTier.steady);
      expect(settled.remainingQuietWindow, Duration.zero);
    });

    test('resets quiet window from the latest signal and honors custom quietWindow', () {
      final t0 = DateTime.utc(2027, 1, 1, 10);
      final t1 = DateTime.utc(2027, 1, 1, 10, 30);
      final engine = CalibrationEngine(
        clock: () => DateTime.utc(2027, 1, 1, 11, 15),
        quietWindow: const Duration(minutes: 60),
      );
      final goal = AccountabilityGoal.create(title: 'Journal', now: t0);

      final e1 = engine.recordSignal(
        goalId: goal.id,
        currentTier: RhythmTier.gentle,
        signal: CalibrationSignal.more,
        occurredAt: t0,
      );
      final e2 = engine.recordSignal(
        goalId: goal.id,
        currentTier: RhythmTier.steady,
        signal: CalibrationSignal.more,
        occurredAt: t1,
      );

      // 45 minutes after t1 (< 60 min): still pending at firm
      final mid = engine.settle(settledTier: RhythmTier.gentle, events: [e2, e1]);
      expect(mid.isSettled, isFalse);
      expect(mid.settledTier, RhythmTier.gentle);
      expect(mid.pendingTier, RhythmTier.firm);
      expect(mid.remainingQuietWindow, const Duration(minutes: 15));

      // 60 minutes after t1: settled to firm
      final done = engine.settle(
        settledTier: RhythmTier.gentle,
        events: [e2, e1],
        now: DateTime.utc(2027, 1, 1, 11, 30),
      );
      expect(done.isSettled, isTrue);
      expect(done.settledTier, RhythmTier.firm);
    });
  });

  group('formatPartnerSafeSummary', () {
    test('outputs only title, partner-safe status, and rhythm label', () {
      final goal = AccountabilityGoal.create(
        title: 'Evening walk',
        rhythm: RhythmTier.steady,
        visibility: GoalVisibility.withFriend,
      );

      expect(
        formatPartnerSafeSummary(goal: goal),
        'Evening walk\nStatus: Not yet checked in\nRhythm: Steady (3x/wk)',
      );

      final onTrack = CheckIn.create(
        goalId: goal.id,
        status: CheckInStatus.onTrack,
        privateNote: 'SECRET_PRIVATE_NOTE_123',
      );
      final showingUp = CheckIn.create(
        goalId: goal.id,
        status: CheckInStatus.showingUp,
        privateNote: 'ANOTHER_PRIVATE_THOUGHT',
      );
      final needGrace = CheckIn.create(
        goalId: goal.id,
        status: CheckInStatus.needGrace,
        privateNote: 'VERY_PERSONAL_DETAIL',
      );

      final onTrackSummary = formatPartnerSafeSummary(goal: goal, latestCheckIn: onTrack);
      expect(onTrackSummary, 'Evening walk\nStatus: Checked In\nRhythm: Steady (3x/wk)');
      expect(onTrackSummary, isNot(contains('SECRET_PRIVATE_NOTE_123')));
      expect(onTrackSummary, isNot(contains(goal.id)));
      expect(onTrackSummary, isNot(contains(onTrack.id)));
      expect(onTrackSummary, isNot(contains('onTrack')));
      expect(onTrackSummary, isNot(contains('more')));
      expect(onTrackSummary, isNot(contains('less')));

      final showingUpSummary = formatPartnerSafeSummary(goal: goal, latestCheckIn: showingUp);
      expect(showingUpSummary, 'Evening walk\nStatus: Checked In\nRhythm: Steady (3x/wk)');
      expect(showingUpSummary, isNot(contains('ANOTHER_PRIVATE_THOUGHT')));
      expect(showingUpSummary, isNot(contains('showingUp')));

      final graceSummary = formatPartnerSafeSummary(
        goal: goal,
        latestCheckIn: needGrace,
        settledRhythm: RhythmTier.gentle,
      );
      expect(graceSummary, 'Evening walk\nStatus: Need Grace\nRhythm: Gentle (1x/wk)');
      expect(graceSummary, isNot(contains('VERY_PERSONAL_DETAIL')));
    });
  });
}
