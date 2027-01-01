import 'package:powersync/powersync.dart';

const String accountabilityGoalsTableName = 'accountability_goals';
const String accountabilityCheckInsTableName = 'accountability_checkins';
const String accountabilityGoalsSyncTableName = 'accountability_goals_sync';
const String accountabilityCheckInsSyncTableName = 'accountability_checkins_sync';
const String accountabilityPrivateNotesTableName = 'accountability_private_notes';
const String accountabilityCalibrationEventsTableName = 'accountability_calibration_events';
const String accountabilityAppSettingsTableName = 'accountability_app_settings';

/// Builds the PowerSync schema for Accountability M0/M1.
///
/// [accountability_goals] and [accountability_checkins] stay [Table.localOnly]
/// under stable names, so reopening a populated M0 database never drops them.
///
/// When [syncEnabled] is true, separate synced tables
/// [accountability_goals_sync] and [accountability_checkins_sync] are added.
/// Existing local-only rows are copied into those tables; the local-only
/// originals are kept. Private notes, raw calibration events, and device
/// settings always remain strictly [Table.localOnly].
Schema accountabilitySchema({bool syncEnabled = false}) {
  const goalColumns = [
    Column.text('title'),
    Column.text('rhythm'),
    Column.text('visibility'),
    Column.text('created_at'),
    Column.text('updated_at'),
    Column.integer('archived'),
  ];

  const checkInColumns = [Column.text('goal_id'), Column.text('status'), Column.text('created_at')];

  const checkInIndexes = [
    Index('idx_accountability_checkins_goal_created', [
      IndexedColumn('goal_id'),
      IndexedColumn.descending('created_at'),
    ]),
  ];

  const goalsTable = Table.localOnly(accountabilityGoalsTableName, goalColumns);
  const checkInsTable = Table.localOnly(
    accountabilityCheckInsTableName,
    checkInColumns,
    indexes: checkInIndexes,
  );

  const privateNotesTable = Table.localOnly(
    accountabilityPrivateNotesTableName,
    [
      Column.text('checkin_id'),
      Column.text('goal_id'),
      Column.text('body'),
      Column.text('created_at'),
    ],
    indexes: [
      Index('idx_accountability_private_notes_checkin', [IndexedColumn('checkin_id')]),
    ],
  );

  const calibrationEventsTable = Table.localOnly(
    accountabilityCalibrationEventsTableName,
    [
      Column.text('goal_id'),
      Column.text('signal'),
      Column.text('previous_tier'),
      Column.text('resulting_tier'),
      Column.text('occurred_at'),
    ],
    indexes: [
      Index('idx_accountability_calibration_goal_time', [
        IndexedColumn('goal_id'),
        IndexedColumn('occurred_at'),
      ]),
    ],
  );

  const appSettingsTable = Table.localOnly(accountabilityAppSettingsTableName, [
    Column.text('value'),
    Column.text('updated_at'),
  ]);

  return Schema([
    goalsTable,
    checkInsTable,
    if (syncEnabled) const Table(accountabilityGoalsSyncTableName, goalColumns),
    if (syncEnabled)
      const Table(accountabilityCheckInsSyncTableName, checkInColumns, indexes: checkInIndexes),
    privateNotesTable,
    calibrationEventsTable,
    appSettingsTable,
  ]);
}
