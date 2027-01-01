import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_accountability_core/refuge_accountability_core.dart';
import 'package:refuge_accountability_storage/refuge_accountability_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('accountabilitySchema', () {
    test('marks every table local-only in M0 default mode', () {
      final schema = accountabilitySchema();
      expect(schema.tables.length, 5);
      for (final table in schema.tables) {
        expect(table.localOnly, isTrue, reason: '${table.name} must be localOnly in M0');
      }
    });

    test(
      'enables sync on goals and checkins with one switch while keeping private tables local',
      () {
        final schema = accountabilitySchema(syncEnabled: true);
        final byName = {for (final table in schema.tables) table.name: table};

        expect(byName[accountabilityGoalsTableName]!.localOnly, isTrue);
        expect(byName[accountabilityCheckInsTableName]!.localOnly, isTrue);
        expect(byName[accountabilityGoalsSyncTableName]!.localOnly, isFalse);
        expect(byName[accountabilityCheckInsSyncTableName]!.localOnly, isFalse);
        expect(byName[accountabilityPrivateNotesTableName]!.localOnly, isTrue);
        expect(byName[accountabilityCalibrationEventsTableName]!.localOnly, isTrue);
        expect(byName[accountabilityAppSettingsTableName]!.localOnly, isTrue);
      },
    );
  });

  group('PowerSyncAccountabilityRepository persistence', () {
    late Directory tempDir;
    late String dbPath;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('accountability-m0-storage-');
      dbPath = '${tempDir.path}/accountability.db';
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('persists goals, atomic check-ins with private notes, calibration events, and opt-in across restart', () async {
      final t0 = DateTime.utc(2027, 1, 1, 9);
      final t1 = DateTime.utc(2027, 1, 1, 9, 30);
      final engine = CalibrationEngine(clock: () => t1);

      final repo1 = await PowerSyncAccountabilityRepository.open(
        path: dbPath,
        calibrationEngine: engine,
      );
      addTearDown(repo1.close);

      expect(await repo1.isModuleEnabled(), isFalse);
      await repo1.setModuleEnabled(enabled: true);

      final goal = AccountabilityGoal.create(
        title: 'Walk after lunch',
        visibility: GoalVisibility.withFriend,
        now: t0,
      );
      await repo1.createGoal(goal);

      final checkIn = CheckIn.create(
        goalId: goal.id,
        status: CheckInStatus.needGrace,
        privateNote: 'SUPER_PRIVATE_JOURNAL_NOTE',
        now: t1,
      );
      await repo1.saveCheckIn(checkIn);

      final event = engine.recordSignal(
        goalId: goal.id,
        currentTier: goal.rhythm,
        signal: CalibrationSignal.more,
        occurredAt: t1,
      );
      await repo1.saveCalibrationEvent(event);

      // Simulate app restart: close completely and reopen from disk.
      await repo1.close();

      final repo2 = await PowerSyncAccountabilityRepository.open(
        path: dbPath,
        calibrationEngine: CalibrationEngine(clock: () => DateTime.utc(2027, 1, 1, 12)),
      );
      addTearDown(repo2.close);

      expect(await repo2.isModuleEnabled(), isTrue);

      final states = await repo2.readLatestStates(now: DateTime.utc(2027, 1, 1, 10));
      expect(states.length, 1);
      final state = states.single;
      expect(state.goal.id, goal.id);
      expect(state.goal.title, 'Walk after lunch');
      expect(state.latestCheckIn?.id, checkIn.id);
      expect(state.latestCheckIn?.status, CheckInStatus.needGrace);
      expect(state.latestCheckIn?.privateNote, 'SUPER_PRIVATE_JOURNAL_NOTE');
      expect(state.calibrationEvents.length, 1);
      // 30 minutes after t1: still inside 2-hour quiet window.
      expect(state.settlement.isSettled, isFalse);
      expect(state.settlement.settledTier, RhythmTier.gentle);
      expect(state.settlement.pendingTier, RhythmTier.steady);

      // After 2-hour quiet window: settled to steady.
      final settledState = await repo2.readLatestState(
        goal.id,
        now: DateTime.utc(2027, 1, 1, 11, 30),
      );
      expect(settledState!.settlement.isSettled, isTrue);
      expect(settledState.settlement.settledTier, RhythmTier.steady);

      // Exports must contain zero private notes, raw signals, or IDs.
      final exports = await repo2.exportPartnerSafeSnapshots(now: DateTime.utc(2027, 1, 1, 11, 30));
      expect(exports.length, 1);
      final export = exports.single;
      expect(export.goalTitle, 'Walk after lunch');
      expect(export.statusLabel, 'Need Grace');
      expect(export.rhythmLabel, 'Steady (3x/wk)');
      expect(export.formattedSummary, isNot(contains('SUPER_PRIVATE_JOURNAL_NOTE')));
      expect(export.formattedSummary, isNot(contains(goal.id)));
      expect(export.formattedSummary, isNot(contains(checkIn.id)));
      expect(export.formattedSummary, isNot(contains('more')));
      expect(export.toAllowlistedMap().keys.toSet(), {'goalTitle', 'status', 'rhythm'});
    });

    test('reopening a populated M0 database with syncEnabled keeps goals and check-ins', () async {
      final tempDir = await Directory.systemTemp.createTemp('accountability-sync-reopen-');
      addTearDown(() async {
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });
      final dbPath = '${tempDir.path}/accountability.db';
      final t0 = DateTime.utc(2027, 1, 1, 9);

      final repo1 = await PowerSyncAccountabilityRepository.open(path: dbPath);
      addTearDown(repo1.close);
      final goal = AccountabilityGoal.create(
        title: 'Keep this goal',
        visibility: GoalVisibility.withFriend,
        now: t0,
      );
      await repo1.createGoal(goal);
      final checkIn = CheckIn.create(
        goalId: goal.id,
        status: CheckInStatus.showingUp,
        privateNote: 'PRIVATE_NOTE_STAYS_LOCAL',
        now: t0.add(const Duration(minutes: 5)),
      );
      await repo1.saveCheckIn(checkIn);
      await repo1.close();

      final repo2 = await PowerSyncAccountabilityRepository.open(path: dbPath, syncEnabled: true);
      addTearDown(repo2.close);
      final states = await repo2.readLatestStates(now: t0.add(const Duration(hours: 1)));
      expect(states, hasLength(1));
      expect(states.single.goal.id, goal.id);
      expect(states.single.goal.title, 'Keep this goal');
      expect(states.single.latestCheckIn?.id, checkIn.id);
      expect(states.single.latestCheckIn?.status, CheckInStatus.showingUp);
      expect(states.single.latestCheckIn?.privateNote, 'PRIVATE_NOTE_STAYS_LOCAL');
    });

    test('partner export excludes Solo goals and keeps With a Friend goals', () async {
      final tempDir = await Directory.systemTemp.createTemp('accountability-solo-export-');
      addTearDown(() async {
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });
      final repo = await PowerSyncAccountabilityRepository.open(
        path: '${tempDir.path}/accountability.db',
      );
      addTearDown(repo.close);

      final solo = AccountabilityGoal.create(
        title: 'Solo journal',
        now: DateTime.utc(2027, 1, 1, 8),
      );
      final shared = AccountabilityGoal.create(
        title: 'Friend walk',
        visibility: GoalVisibility.withFriend,
        now: DateTime.utc(2027, 1, 1, 9),
      );
      await repo.createGoal(solo);
      await repo.createGoal(shared);

      final exports = await repo.exportPartnerSafeSnapshots();
      expect(exports.map((item) => item.goalTitle), ['Friend walk']);
      expect(exports.single.formattedSummary, isNot(contains('Solo journal')));
    });

    test('latest check-in uses chronological order across mixed timestamp text', () async {
      final tempDir = await Directory.systemTemp.createTemp('accountability-time-order-');
      addTearDown(() async {
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });
      final repo = await PowerSyncAccountabilityRepository.open(
        path: '${tempDir.path}/accountability.db',
      );
      addTearDown(repo.close);

      final goal = AccountabilityGoal.create(
        title: 'Order check',
        visibility: GoalVisibility.withFriend,
        now: DateTime.utc(2027, 1, 1, 8),
      );
      await repo.createGoal(goal);
      await repo.saveCheckIn(
        CheckIn.create(
          goalId: goal.id,
          status: CheckInStatus.onTrack,
          now: DateTime.utc(2027, 1, 1, 9),
        ),
      );
      await repo.saveCheckIn(
        CheckIn.create(
          goalId: goal.id,
          status: CheckInStatus.needGrace,
          now: DateTime.utc(2027, 1, 1, 9, 0, 0, 500),
        ),
      );

      final state = await repo.readLatestState(goal.id);
      expect(state!.latestCheckIn?.status, CheckInStatus.needGrace);
    });
  });
}
