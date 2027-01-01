import 'package:refuge_accountability_core/refuge_accountability_core.dart';

/// Combined latest view of a goal, its latest check-in, and rhythm settlement.
class GoalLatestState {
  const GoalLatestState({
    required this.goal,
    required this.latestCheckIn,
    required this.calibrationEvents,
    required this.settlement,
  });

  final AccountabilityGoal goal;
  final CheckIn? latestCheckIn;
  final List<CalibrationEvent> calibrationEvents;
  final RhythmSettlement settlement;
}

/// Strictly allowlisted partner-safe export snapshot for a goal.
///
/// Contains only the goal title, partner-safe status label, and settled rhythm
/// label. Private notes, raw calibration signals, and IDs are never included.
class PartnerSafeExport {
  const PartnerSafeExport({
    required this.goalTitle,
    required this.statusLabel,
    required this.rhythmLabel,
    required this.formattedSummary,
  });

  final String goalTitle;
  final String statusLabel;
  final String rhythmLabel;
  final String formattedSummary;

  Map<String, String> toAllowlistedMap() => {
    'goalTitle': goalTitle,
    'status': statusLabel,
    'rhythm': rhythmLabel,
  };
}

/// Local-first persistence contract for Accountability M0.
abstract interface class AccountabilityRepository {
  Future<bool> isModuleEnabled();

  Future<void> setModuleEnabled({required bool enabled});

  Future<AccountabilityGoal> createGoal(AccountabilityGoal goal);

  Future<AccountabilityGoal> updateGoal(AccountabilityGoal goal);

  /// Persists [checkIn] and any non-null [CheckIn.privateNote] atomically.
  Future<CheckIn> saveCheckIn(CheckIn checkIn);

  Future<CalibrationEvent> saveCalibrationEvent(CalibrationEvent event);

  Future<List<GoalLatestState>> readLatestStates({DateTime? now});

  Future<GoalLatestState?> readLatestState(String goalId, {DateTime? now});

  /// Exports strictly partner-safe snapshots without reading private notes or
  /// leaking raw calibration events.
  Future<List<PartnerSafeExport>> exportPartnerSafeSnapshots({DateTime? now});

  Future<void> close();
}
