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
    this._syncEnabled = false,
  }) : _db = database,
       _engine = calibrationEngine ?? CalibrationEngine();

  static const String _moduleEnabledSettingKey = 'module_enabled';

  final PowerSyncDatabase _db;
  final CalibrationEngine _engine;
  final bool _syncEnabled;

  /// Opens and initializes a standalone local-only PowerSync database at [path].
  ///
  /// Goals and check-ins stay in local-only tables with stable names. When
  /// [syncEnabled] is true, existing rows are copied into separate synced
  /// tables and the local-only originals are kept.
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
    final repository = PowerSyncAccountabilityRepository(
      database: database,
      calibrationEngine: calibrationEngine,
      syncEnabled: syncEnabled,
    );
    if (syncEnabled) {
      await repository._copyLocalRowsIntoSyncTables();
    }
    return repository;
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
    final nowIso = _encodeTimestamp(DateTime.now());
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
      _goalValues(goal),
    );
    await _mirrorGoal(goal);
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
        _encodeTimestamp(goal.updatedAt),
        goal.archived ? 1 : 0,
        goal.id,
      ],
    );
    await _mirrorGoal(goal);
    return goal;
  }

  @override
  Future<CheckIn> saveCheckIn(CheckIn checkIn) async {
    await _db.writeTransaction((tx) async {
      final createdAtIso = _encodeTimestamp(checkIn.createdAt);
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

      if (_syncEnabled) {
        await tx.execute(
          'INSERT OR REPLACE INTO $accountabilityCheckInsSyncTableName '
          '(id, goal_id, status, created_at) VALUES (?, ?, ?, ?)',
          [checkIn.id, checkIn.goalId, checkIn.status.name, createdAtIso],
        );
      }
    });
    return checkIn;
  }

  @override
  Future<CalibrationEvent> saveCalibrationEvent(CalibrationEvent event) async {
    await _db.writeTransaction((tx) async {
      final occurredAtIso = _encodeTimestamp(event.occurredAt);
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
    final goals = await _readGoals();
    final results = <GoalLatestState>[];
    for (final goal in goals) {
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
    final goals = await _readGoals();
    final exports = <PartnerSafeExport>[];
    for (final goal in goals) {
      // Solo goals stay owner-only unless the user explicitly shares that goal.
      if (goal.visibility == GoalVisibility.solo) {
        continue;
      }
      final latestCheckIn = await _latestCheckIn(goal.id, includePrivateNote: false);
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

  Future<List<AccountabilityGoal>> _readGoals() async {
    final goalRows = await _db.getAll(
      'SELECT id, title, rhythm, visibility, created_at, updated_at, archived '
      'FROM $accountabilityGoalsTableName '
      'WHERE archived = 0',
    );
    final goals = goalRows.map(_goalFromRow).toList()
      ..sort((a, b) {
        final byTime = b.createdAt.compareTo(a.createdAt);
        return byTime != 0 ? byTime : b.id.compareTo(a.id);
      });
    return goals;
  }

  Future<GoalLatestState> _buildLatestState(AccountabilityGoal goal, {DateTime? now}) async {
    final latestCheckIn = await _latestCheckIn(goal.id, includePrivateNote: true);
    final events = await _readCalibrationEvents(goal.id);
    final settlement = _engine.settle(settledTier: goal.rhythm, events: events, now: now);
    return GoalLatestState(
      goal: goal,
      latestCheckIn: latestCheckIn,
      calibrationEvents: events,
      settlement: settlement,
    );
  }

  Future<CheckIn?> _latestCheckIn(String goalId, {required bool includePrivateNote}) async {
    final rows = includePrivateNote
        ? await _db.getAll(
            'SELECT c.id, c.goal_id, c.status, c.created_at, n.body AS private_note '
            'FROM $accountabilityCheckInsTableName c '
            'LEFT JOIN $accountabilityPrivateNotesTableName n ON n.checkin_id = c.id '
            'WHERE c.goal_id = ?',
            [goalId],
          )
        : await _db.getAll(
            'SELECT id, goal_id, status, created_at '
            'FROM $accountabilityCheckInsTableName '
            'WHERE goal_id = ?',
            [goalId],
          );
    if (rows.isEmpty) {
      return null;
    }
    final checkIns = rows.map(_checkInFromRow).toList()
      ..sort((a, b) {
        final byTime = b.createdAt.compareTo(a.createdAt);
        return byTime != 0 ? byTime : b.id.compareTo(a.id);
      });
    return checkIns.first;
  }

  Future<List<CalibrationEvent>> _readCalibrationEvents(String goalId) async {
    final rows = await _db.getAll(
      'SELECT id, goal_id, signal, previous_tier, resulting_tier, occurred_at '
      'FROM $accountabilityCalibrationEventsTableName '
      'WHERE goal_id = ?',
      [goalId],
    );
    final events = rows.map(_calibrationEventFromRow).toList()
      ..sort((a, b) {
        final byTime = a.occurredAt.compareTo(b.occurredAt);
        return byTime != 0 ? byTime : a.id.compareTo(b.id);
      });
    return events;
  }

  Future<void> _copyLocalRowsIntoSyncTables() async {
    await _db.writeTransaction((tx) async {
      await tx.execute(
        'INSERT OR IGNORE INTO $accountabilityGoalsSyncTableName '
        '(id, title, rhythm, visibility, created_at, updated_at, archived) '
        'SELECT id, title, rhythm, visibility, created_at, updated_at, archived '
        'FROM $accountabilityGoalsTableName',
      );
      await tx.execute(
        'INSERT OR IGNORE INTO $accountabilityCheckInsSyncTableName '
        '(id, goal_id, status, created_at) '
        'SELECT id, goal_id, status, created_at '
        'FROM $accountabilityCheckInsTableName',
      );
    });
  }

  Future<void> _mirrorGoal(AccountabilityGoal goal) async {
    if (!_syncEnabled) {
      return;
    }
    await _db.execute(
      'INSERT OR REPLACE INTO $accountabilityGoalsSyncTableName '
      '(id, title, rhythm, visibility, created_at, updated_at, archived) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      _goalValues(goal),
    );
  }

  List<Object?> _goalValues(AccountabilityGoal goal) => [
    goal.id,
    goal.title,
    goal.rhythm.name,
    goal.visibility.name,
    _encodeTimestamp(goal.createdAt),
    _encodeTimestamp(goal.updatedAt),
    goal.archived ? 1 : 0,
  ];

  /// Fixed-width UTC timestamps so text order matches chronological order.
  static String _encodeTimestamp(DateTime value) {
    final utc = value.toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    String three(int n) => n.toString().padLeft(3, '0');
    final micros = utc.microsecond.toString().padLeft(3, '0');
    return '${utc.year.toString().padLeft(4, '0')}-${two(utc.month)}-${two(utc.day)}'
        'T${two(utc.hour)}:${two(utc.minute)}:${two(utc.second)}'
        '.${three(utc.millisecond)}${micros}Z';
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
