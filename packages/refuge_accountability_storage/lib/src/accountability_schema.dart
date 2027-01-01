import 'package:powersync/powersync.dart';

const String accountabilityGoalsTableName = 'accountability_goals';
const String accountabilityCheckInsTableName = 'accountability_checkins';
const String accountabilityPrivateNotesTableName = 'accountability_private_notes';
const String accountabilityCalibrationEventsTableName = 'accountability_calibration_events';
const String accountabilityAppSettingsTableName = 'accountability_app_settings';

/// Builds the PowerSync schema for Accountability M0/M1.
///
/// In M0 ([syncEnabled] == false), every table is [Table.localOnly] and the
/// app never connects to a sync service.
///
/// In M1 ([syncEnabled] == true), [accountability_goals] and
/// [accountability_checkins] switch to synced tables with a single toggle
/// without migrating or copying data, while private notes, raw calibration
/// events, and device settings always remain strictly [Table.localOnly].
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

  final goalsTable = syncEnabled
      ? const Table(accountabilityGoalsTableName, goalColumns)
      : const Table.localOnly(accountabilityGoalsTableName, goalColumns);

  final checkInsTable = syncEnabled
      ? const Table(accountabilityCheckInsTableName, checkInColumns, indexes: checkInIndexes)
      : const Table.localOnly(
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
    privateNotesTable,
    calibrationEventsTable,
    appSettingsTable,
  ]);
}
