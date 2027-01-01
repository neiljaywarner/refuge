import 'package:powersync/powersync.dart';
import 'package:refuge_accountability_core/refuge_accountability_core.dart';

import 'accountability_repository.dart';
import 'accountability_schema.dart';

/// PowerSync local-only implementation of [AccountabilityRepository].
///
/// Creates and manages its own standalone local database and never connects to
/// a remote sync service in M0.
class PowerSyncAccountabilityRepository implements AccountabilityRepository {
  PowerSyncAccountabilityRepository({
    required PowerSyncDatabase database,
    CalibrationEngine? calibrationEngine,
  }) : _db = database,
       _engine = calibrationEngine ?? CalibrationEngine();

  static const String _moduleEnabledSettingKey = 'module_enabled';

  final PowerSyncDatabase _db;
  final CalibrationEngine _engine;

  /// Opens and initializes a standalone local-only PowerSync database at [path].
  static Future<PowerSyncAccountabilityRepository> open({
    required String path,
    bool syncEnabled = false,
    CalibrationEngine? calibrationEngine,
  }) async {
    final database = PowerSyncDatabase(
      schema: accountabilitySchema(syncEnabled: syncEnabled),
      path: path,
    );
    await database.initialize();
    return PowerSyncAccountabilityRepository(
      database: database,
      calibrationEngine: calibrationEngine,
    );
  }

  @override
  Future<bool> isModuleEnabled() async {
    final row = await _db.getOptional(
      'SELECT value FROM $accountabilityAppSettingsTableName WHERE id = ?',
      [_moduleEnabledSettingKey],
    );
    return row?['value'] == 'true';
  }

  @override
  Future<void> setModuleEnabled({required bool enabled}) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    await _db.execute(
      'INSERT OR REPLACE INTO $accountabilityAppSettingsTableName (id, value, updated_at) '
      'VALUES (?, ?, ?)',
      [_moduleEnabledSettingKey, enabled ? 'true' : 'false', nowIso],
    );
  }

  @override
  Future<AccountabilityGoal> createGoal(AccountabilityGoal goal) async {
    await _db.execute(
      'INSERT INTO $accountabilityGoalsTableName '
      '(id, title, rhythm, visibility, created_at, updated_at, archived) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      [
        goal.id,
        goal.title,
        goal.rhythm.name,
        goal.visibility.name,
        goal.createdAt.toUtc().toIso8601String(),
        goal.updatedAt.toUtc().toIso8601String(),
        goal.archived ? 1 : 0,
      ],
    );
    return goal;
  }

  @override
  Future<AccountabilityGoal> updateGoal(AccountabilityGoal goal) async {
    await _db.execute(
      'UPDATE $accountabilityGoalsTableName '
      'SET title = ?, rhythm = ?, visibility = ?, updated_at = ?, archived = ? '
      'WHERE id = ?',
      [
        goal.title,
        goal.rhythm.name,
        goal.visibility.name,
        goal.updatedAt.toUtc().toIso8601String(),
        goal.archived ? 1 : 0,
        goal.id,
      ],
    );
    return goal;
  }

  @override
  Future<CheckIn> saveCheckIn(CheckIn checkIn) async {
    await _db.writeTransaction((tx) async {
      final createdAtIso = checkIn.createdAt.toUtc().toIso8601String();
      await tx.execute(
        'INSERT INTO $accountabilityCheckInsTableName (id, goal_id, status, created_at) '
        'VALUES (?, ?, ?, ?)',
        [checkIn.id, checkIn.goalId, checkIn.status.name, createdAtIso],
      );

      final note = checkIn.privateNote;
      if (note != null && note.trim().isNotEmpty) {
        final noteId = UuidV7.generate(now: checkIn.createdAt);
        await tx.execute(
          'INSERT INTO $accountabilityPrivateNotesTableName '
          '(id, checkin_id, goal_id, body, created_at) '
          'VALUES (?, ?, ?, ?, ?)',
          [noteId, checkIn.id, checkIn.goalId, note.trim(), createdAtIso],
        );
      }
    });
    return checkIn;
  }

  @override
  Future<CalibrationEvent> saveCalibrationEvent(CalibrationEvent event) async {
    await _db.writeTransaction((tx) async {
      final occurredAtIso = event.occurredAt.toUtc().toIso8601String();
      await tx.execute(
        'INSERT INTO $accountabilityCalibrationEventsTableName '
        '(id, goal_id, signal, previous_tier, resulting_tier, occurred_at) '
        'VALUES (?, ?, ?, ?, ?, ?)',
        [
          event.id,
          event.goalId,
          event.signal.name,
          event.previousTier.name,
          event.resultingTier.name,
          occurredAtIso,
        ],
      );
      await tx.execute('UPDATE $accountabilityGoalsTableName SET updated_at = ? WHERE id = ?', [
        occurredAtIso,
        event.goalId,
      ]);
    });
    return event;
  }

  @override
  Future<List<GoalLatestState>> readLatestStates({DateTime? now}) async {
    final goalRows = await _db.getAll(
      'SELECT id, title, rhythm, visibility, created_at, updated_at, archived '
      'FROM $accountabilityGoalsTableName '
      'WHERE archived = 0 '
      'ORDER BY created_at DESC, id DESC',
    );
    final results = <GoalLatestState>[];
    for (final row in goalRows) {
      final goal = _goalFromRow(row);
      results.add(await _buildLatestState(goal, now: now));
    }
    return results;
  }

  @override
  Future<GoalLatestState?> readLatestState(String goalId, {DateTime? now}) async {
    final row = await _db.getOptional(
      'SELECT id, title, rhythm, visibility, created_at, updated_at, archived '
      'FROM $accountabilityGoalsTableName WHERE id = ?',
      [goalId],
    );
    if (row == null) {
      return null;
    }
    return _buildLatestState(_goalFromRow(row), now: now);
  }

  @override
  Future<List<PartnerSafeExport>> exportPartnerSafeSnapshots({DateTime? now}) async {
    final goalRows = await _db.getAll(
      'SELECT id, title, rhythm, visibility, created_at, updated_at, archived '
      'FROM $accountabilityGoalsTableName '
      'WHERE archived = 0 '
      'ORDER BY created_at DESC, id DESC',
    );

    final exports = <PartnerSafeExport>[];
    for (final row in goalRows) {
      final goal = _goalFromRow(row);
      // Read latest check-in status ONLY from accountability_checkins; never query private notes.
      final latestRow = await _db.getOptional(
        'SELECT id, goal_id, status, created_at '
        'FROM $accountabilityCheckInsTableName '
        'WHERE goal_id = ? '
        'ORDER BY created_at DESC, id DESC LIMIT 1',
        [goal.id],
      );
      final latestCheckIn = latestRow == null ? null : _checkInFromRow(latestRow);
      final events = await _readCalibrationEvents(goal.id);
      final settlement = _engine.settle(settledTier: goal.rhythm, events: events, now: now);
      final statusLabel = latestCheckIn?.status.partnerSafeLabel ?? 'Not yet checked in';
      final rhythmLabel = settlement.settledTier.label;
      final summary = formatPartnerSafeSummary(
        goal: goal,
        latestCheckIn: latestCheckIn,
        settledRhythm: settlement.settledTier,
      );
      exports.add(
        PartnerSafeExport(
          goalTitle: goal.title,
          statusLabel: statusLabel,
          rhythmLabel: rhythmLabel,
          formattedSummary: summary,
        ),
      );
    }
    return exports;
  }

  @override
  Future<void> close() => _db.close();

  Future<GoalLatestState> _buildLatestState(AccountabilityGoal goal, {DateTime? now}) async {
    final checkInRow = await _db.getOptional(
      'SELECT c.id, c.goal_id, c.status, c.created_at, n.body AS private_note '
      'FROM $accountabilityCheckInsTableName c '
      'LEFT JOIN $accountabilityPrivateNotesTableName n ON n.checkin_id = c.id '
      'WHERE c.goal_id = ? '
      'ORDER BY c.created_at DESC, c.id DESC LIMIT 1',
      [goal.id],
    );
    final latestCheckIn = checkInRow == null ? null : _checkInFromRow(checkInRow);
    final events = await _readCalibrationEvents(goal.id);
    final settlement = _engine.settle(settledTier: goal.rhythm, events: events, now: now);
    return GoalLatestState(
      goal: goal,
      latestCheckIn: latestCheckIn,
      calibrationEvents: events,
      settlement: settlement,
    );
  }

  Future<List<CalibrationEvent>> _readCalibrationEvents(String goalId) async {
    final rows = await _db.getAll(
      'SELECT id, goal_id, signal, previous_tier, resulting_tier, occurred_at '
      'FROM $accountabilityCalibrationEventsTableName '
      'WHERE goal_id = ? '
      'ORDER BY occurred_at ASC, id ASC',
      [goalId],
    );
    return rows.map(_calibrationEventFromRow).toList(growable: false);
  }

  AccountabilityGoal _goalFromRow(Map<String, Object?> row) => AccountabilityGoal(
    id: row['id'] as String,
    title: row['title'] as String,
    rhythm: RhythmTier.values.byName(row['rhythm'] as String),
    visibility: GoalVisibility.values.byName(row['visibility'] as String),
    createdAt: DateTime.parse(row['created_at'] as String).toUtc(),
    updatedAt: DateTime.parse(row['updated_at'] as String).toUtc(),
    archived: (row['archived'] as int? ?? 0) != 0,
  );

  CheckIn _checkInFromRow(Map<String, Object?> row) => CheckIn(
    id: row['id'] as String,
    goalId: row['goal_id'] as String,
    status: CheckInStatus.values.byName(row['status'] as String),
    createdAt: DateTime.parse(row['created_at'] as String).toUtc(),
    privateNote: row['private_note'] as String?,
  );

  CalibrationEvent _calibrationEventFromRow(Map<String, Object?> row) => CalibrationEvent(
    id: row['id'] as String,
    goalId: row['goal_id'] as String,
    signal: CalibrationSignal.values.byName(row['signal'] as String),
    previousTier: RhythmTier.values.byName(row['previous_tier'] as String),
    resultingTier: RhythmTier.values.byName(row['resulting_tier'] as String),
    occurredAt: DateTime.parse(row['occurred_at'] as String).toUtc(),
  );
}
