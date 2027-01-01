import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:refuge_accountability_core/refuge_accountability_core.dart';
import 'package:refuge_accountability_storage/refuge_accountability_storage.dart';
import 'package:refuge_accountability_ui/refuge_accountability_ui.dart';

typedef ShareSummaryHandler = Future<void> Function(String summary);

Future<void> _copySummaryToClipboard(String summary) =>
    Clipboard.setData(ClipboardData(text: summary));

/// Standalone single-screen Accountability M0 home wired to local-only PowerSync storage.
class AccountabilityHomeScreen extends HookWidget {
  const AccountabilityHomeScreen({
    required this.repository,
    this.calibrationEngine,
    this.onShareSummary = _copySummaryToClipboard,
    super.key,
  });

  final AccountabilityRepository repository;
  final CalibrationEngine? calibrationEngine;
  final ShareSummaryHandler onShareSummary;

  @override
  Widget build(BuildContext context) {
    final engine = useMemoized(() => calibrationEngine ?? CalibrationEngine(), [calibrationEngine]);
    final isLoading = useState(true);
    final isEnabled = useState(false);
    final goalStates = useState<List<GoalLatestState>>(const []);

    Future<void> reload() async {
      final enabled = await repository.isModuleEnabled();
      final states = enabled ? await repository.readLatestStates() : const <GoalLatestState>[];
      if (!context.mounted) {
        return;
      }
      isEnabled.value = enabled;
      goalStates.value = states;
      isLoading.value = false;
    }

    useEffect(() {
      unawaited(reload());
      return null;
    }, [repository]);

    Future<void> handleEnable() async {
      await repository.setModuleEnabled(enabled: true);
      await reload();
    }

    Future<void> handleCreateGoal({
      required String title,
      required RhythmTier rhythm,
      required GoalVisibility visibility,
    }) async {
      final goal = AccountabilityGoal.create(title: title, rhythm: rhythm, visibility: visibility);
      await repository.createGoal(goal);
      await reload();
    }

    Future<void> handleCheckIn(
      AccountabilityGoal goal, {
      required CheckInStatus status,
      String? privateNote,
    }) async {
      final checkIn = CheckIn.create(goalId: goal.id, status: status, privateNote: privateNote);
      await repository.saveCheckIn(checkIn);
      await reload();
    }

    Future<void> handleCalibration(GoalLatestState state, CalibrationSignal signal) async {
      final event = engine.recordSignal(
        goalId: state.goal.id,
        currentTier: state.settlement.pendingTier,
        signal: signal,
      );
      await repository.saveCalibrationEvent(event);
      await reload();
    }

    Future<void> handleShare(GoalLatestState state) async {
      if (state.goal.visibility == GoalVisibility.solo) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Share a Solo goal?'),
            content: const Text(
              'This goal is currently marked Solo. Only the goal title, last status, '
              'and settled rhythm label will be included. Private notes are never shared.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Share Calm Update'),
              ),
            ],
          ),
        );
        if (confirmed != true) {
          return;
        }
      }

      final summary = formatPartnerSafeSummary(
        goal: state.goal,
        latestCheckIn: state.latestCheckIn,
        settledRhythm: state.settlement.settledTier,
      );
      await onShareSummary(summary);
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Calm update copied. Private notes were not included.')),
      );
    }

    if (isLoading.value) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (!isEnabled.value) {
      return RefugeAccountabilityOptInScreen(onEnable: () => unawaited(handleEnable()));
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Calm New Year Goals')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                RefugeGoalCreateForm(
                  onCreate:
                      ({
                        required String title,
                        required RhythmTier rhythm,
                        required GoalVisibility visibility,
                      }) => unawaited(
                        handleCreateGoal(title: title, rhythm: rhythm, visibility: visibility),
                      ),
                ),
                const SizedBox(height: 16),
                if (goalStates.value.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        'No goals yet. Add one calm goal above when you are ready.',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  )
                else
                  for (final state in goalStates.value) ...[
                    RefugeCheckInCard(
                      key: ValueKey(state.goal.id),
                      goal: state.goal,
                      latestCheckIn: state.latestCheckIn,
                      settlement: state.settlement,
                      onCheckIn: ({required CheckInStatus status, String? privateNote}) =>
                          unawaited(
                            handleCheckIn(state.goal, status: status, privateNote: privateNote),
                          ),
                      onCalibrationSignal: (signal) => unawaited(handleCalibration(state, signal)),
                      onShare: () => unawaited(handleShare(state)),
                    ),
                    const SizedBox(height: 16),
                  ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
