import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_accountability_core/refuge_accountability_core.dart';
import 'package:refuge_accountability_storage/refuge_accountability_storage.dart';

/// Sociable storage coverage: real core models plus real PowerSync storage.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('real core models persist through PowerSync and survive restart', () async {
    final dir = await Directory.systemTemp.createTemp('storage-sociable-');
    addTearDown(() async {
      if (dir.existsSync()) {
        await dir.delete(recursive: true);
      }
    });
    final path = '${dir.path}/sociable.db';
    final now = DateTime.utc(2027, 1, 1, 9);
    final engine = CalibrationEngine(clock: () => now);

    final repo = await PowerSyncAccountabilityRepository.open(
      path: path,
      calibrationEngine: engine,
    );
    await repo.setModuleEnabled(enabled: true);
    final goal = AccountabilityGoal.create(
      title: 'Sociable walk',
      visibility: GoalVisibility.withFriend,
      now: now,
    );
    await repo.createGoal(goal);
    await repo.saveCheckIn(
      CheckIn.create(
        goalId: goal.id,
        status: CheckInStatus.needGrace,
        privateNote: 'sociable private note',
        now: now,
      ),
    );
    await repo.saveCalibrationEvent(
      engine.recordSignal(
        goalId: goal.id,
        currentTier: goal.rhythm,
        signal: CalibrationSignal.more,
        occurredAt: now,
      ),
    );
    await repo.close();

    final reopened = await PowerSyncAccountabilityRepository.open(
      path: path,
      calibrationEngine: CalibrationEngine(clock: () => now.add(const Duration(hours: 3))),
    );
    addTearDown(reopened.close);
    final state = await reopened.readLatestState(goal.id, now: now.add(const Duration(hours: 3)));
    expect(await reopened.isModuleEnabled(), isTrue);
    expect(state!.goal.title, 'Sociable walk');
    expect(state.latestCheckIn?.status, CheckInStatus.needGrace);
    expect(state.latestCheckIn?.privateNote, 'sociable private note');
    expect(state.settlement.isSettled, isTrue);
    expect(state.settlement.settledTier, RhythmTier.steady);

    final exports = await reopened.exportPartnerSafeSnapshots(
      now: now.add(const Duration(hours: 3)),
    );
    expect(exports.single.formattedSummary, isNot(contains('sociable private note')));
  });
}
