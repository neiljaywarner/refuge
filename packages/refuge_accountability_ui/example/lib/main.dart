// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:refuge_accountability_core/refuge_accountability_core.dart';
import 'package:refuge_accountability_ui/refuge_accountability_ui.dart';

void main() => runApp(const UiExampleApp());

/// Runs the UI package in isolation with in-memory state only.
class UiExampleApp extends StatelessWidget {
  const UiExampleApp({super.key});

  @override
  Widget build(BuildContext context) =>
      MaterialApp(theme: RefugeAccountabilityTheme.light(), home: const UiExampleHome());
}

class UiExampleHome extends HookWidget {
  const UiExampleHome({super.key});

  @override
  Widget build(BuildContext context) {
    final enabled = useState(false);
    final goals = useState<List<AccountabilityGoal>>(const []);
    final checkIns = useState<Map<String, CheckIn>>(const {});
    final engine = useMemoized(CalibrationEngine.new);

    if (!enabled.value) {
      return RefugeAccountabilityOptInScreen(onEnable: () => enabled.value = true);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('UI example')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          RefugeGoalCreateForm(
            onCreate:
                ({
                  required String title,
                  required RhythmTier rhythm,
                  required GoalVisibility visibility,
                }) {
                  goals.value = [
                    ...goals.value,
                    AccountabilityGoal.create(title: title, rhythm: rhythm, visibility: visibility),
                  ];
                },
          ),
          const SizedBox(height: 16),
          for (final goal in goals.value) ...[
            RefugeCheckInCard(
              goal: goal,
              latestCheckIn: checkIns.value[goal.id],
              settlement: engine.settle(settledTier: goal.rhythm, events: const []),
              onCheckIn: ({required CheckInStatus status, String? privateNote}) {
                checkIns.value = {
                  ...checkIns.value,
                  goal.id: CheckIn.create(
                    goalId: goal.id,
                    status: status,
                    privateNote: privateNote,
                  ),
                };
              },
              onCalibrationSignal: (_) {},
            ),
            const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }
}
