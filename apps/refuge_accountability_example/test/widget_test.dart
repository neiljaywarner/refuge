// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_accountability_core/refuge_accountability_core.dart';
import 'package:refuge_accountability_example/src/accountability_app.dart';
import 'package:refuge_accountability_storage/refuge_accountability_storage.dart';

class _InMemoryAccountabilityRepository implements AccountabilityRepository {
  _InMemoryAccountabilityRepository({CalibrationEngine? engine})
    : _engine = engine ?? CalibrationEngine();

  final CalibrationEngine _engine;
  bool _enabled = false;
  final List<AccountabilityGoal> _goals = [];
  final Map<String, List<CheckIn>> _checkIns = {};
  final Map<String, List<CalibrationEvent>> _events = {};

  @override
  Future<bool> isModuleEnabled() async => _enabled;

  @override
  Future<void> setModuleEnabled({required bool enabled}) async {
    _enabled = enabled;
  }

  @override
  Future<AccountabilityGoal> createGoal(AccountabilityGoal goal) async {
    _goals.insert(0, goal);
    return goal;
  }

  @override
  Future<AccountabilityGoal> updateGoal(AccountabilityGoal goal) async {
    final index = _goals.indexWhere((g) => g.id == goal.id);
    if (index != -1) {
      _goals[index] = goal;
    }
    return goal;
  }

  @override
  Future<CheckIn> saveCheckIn(CheckIn checkIn) async {
    _checkIns.putIfAbsent(checkIn.goalId, () => []).insert(0, checkIn);
    return checkIn;
  }

  @override
  Future<CalibrationEvent> saveCalibrationEvent(CalibrationEvent event) async {
    _events.putIfAbsent(event.goalId, () => []).add(event);
    return event;
  }

  @override
  Future<List<GoalLatestState>> readLatestStates({DateTime? now}) async => [
    for (final goal in _goals) _buildState(goal, now: now),
  ];

  @override
  Future<GoalLatestState?> readLatestState(String goalId, {DateTime? now}) async {
    for (final goal in _goals) {
      if (goal.id == goalId) {
        return _buildState(goal, now: now);
      }
    }
    return null;
  }

  @override
  Future<List<PartnerSafeExport>> exportPartnerSafeSnapshots({DateTime? now}) async => [
    for (final goal in _goals) _exportGoal(goal, now: now),
  ];

  @override
  Future<void> close() async {}

  GoalLatestState _buildState(AccountabilityGoal goal, {DateTime? now}) {
    final checkIns = _checkIns[goal.id] ?? const [];
    final events = _events[goal.id] ?? const [];
    final settlement = _engine.settle(settledTier: goal.rhythm, events: events, now: now);
    return GoalLatestState(
      goal: goal,
      latestCheckIn: checkIns.isEmpty ? null : checkIns.first,
      calibrationEvents: events,
      settlement: settlement,
    );
  }

  PartnerSafeExport _exportGoal(AccountabilityGoal goal, {DateTime? now}) {
    final state = _buildState(goal, now: now);
    final summary = formatPartnerSafeSummary(
      goal: goal,
      latestCheckIn: state.latestCheckIn,
      settledRhythm: state.settlement.settledTier,
    );
    return PartnerSafeExport(
      goalTitle: goal.title,
      statusLabel: state.latestCheckIn?.status.partnerSafeLabel ?? 'Not yet checked in',
      rhythmLabel: state.settlement.settledTier.label,
      formattedSummary: summary,
    );
  }
}

void main() {
  testWidgets(
    'Full M0 flow at 2.0x text scale with Solo confirmation and zero private note leaks',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = _InMemoryAccountabilityRepository();
      String? sharedText;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(320, 640), textScaler: TextScaler.linear(2.0)),
          child: RefugeAccountabilityApp(
            repository: repo,
            onShareSummary: (summary) async => sharedText = summary,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 1. Opt-in screen gates the home screen.
      await tester.ensureVisible(find.text('Enable Accountability'));
      await tester.tap(find.text('Enable Accountability'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 2. Create a Solo goal (default Gentle & Solo).
      await tester.enterText(find.byType(TextField).first, 'Morning stretch');
      await tester.drag(find.byType(ListView), const Offset(0, -250));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Goal'));
      await tester.pumpAndSettle();
      expect(find.text('Morning stretch'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 3. Check in with a private note.
      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'TOP_SECRET_PRIVATE_NOTE');
      await tester.drag(find.byType(ListView), const Offset(0, 200));
      await tester.pumpAndSettle();
      await tester.tap(find.text('On Track'));
      await tester.pumpAndSettle();

      // 4. Share Calm Update on a Solo goal requires explicit confirmation.
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share Calm Update'));
      await tester.pumpAndSettle();

      expect(find.text('Share a Solo goal?'), findsOneWidget);
      expect(sharedText, isNull);

      await tester.tap(find.widgetWithText(FilledButton, 'Share Calm Update'));
      await tester.pumpAndSettle();

      expect(sharedText, isNotNull);
      expect(sharedText, contains('Morning stretch'));
      expect(sharedText, contains('Status: Checked In'));
      expect(sharedText, contains('Rhythm: Gentle (1x/wk)'));
      expect(sharedText, isNot(contains('TOP_SECRET_PRIVATE_NOTE')));
      expect(tester.takeException(), isNull);
    },
  );
}
