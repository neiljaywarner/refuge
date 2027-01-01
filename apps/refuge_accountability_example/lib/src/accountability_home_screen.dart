import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:refuge_accountability_core/refuge_accountability_core.dart';
import 'package:refuge_accountability_storage/refuge_accountability_storage.dart';
import 'package:refuge_accountability_ui/refuge_accountability_ui.dart';

import 'shared_calm_card.dart';
import 'shared_calm_card_screen.dart';

typedef ShareSummaryHandler = Future<void> Function(String summary);

Future<void> _copySummaryToClipboard(String summary) =>
    Clipboard.setData(ClipboardData(text: summary));

/// Standalone single-screen Accountability M0 home wired to local-only PowerSync storage,
/// including pre-share preview and read-only shared calm card viewing.
class AccountabilityHomeScreen extends HookWidget {
  const AccountabilityHomeScreen({
    required this.repository,
    this.calibrationEngine,
    this.onShareSummary = _copySummaryToClipboard,
    this.shareBaseUri,
    this.initialSharedCardInput,
    super.key,
  });

  final AccountabilityRepository repository;
  final CalibrationEngine? calibrationEngine;
  final ShareSummaryHandler onShareSummary;
  final Uri? shareBaseUri;
  final String? initialSharedCardInput;

  @override
  Widget build(BuildContext context) {
    final engine = useMemoized(() => calibrationEngine ?? CalibrationEngine(), [calibrationEngine]);
    final isLoading = useState(true);
    final isEnabled = useState(false);
    final goalStates = useState<List<GoalLatestState>>(const []);
    final activeSharedCard = useState<SharedCalmCardParseResult?>(
      initialSharedCardInput != null
          ? SharedCalmCardCodec.decode(initialSharedCardInput!)
          : (SharedCalmCardCodec.hasCardFragment(Uri.base)
                ? SharedCalmCardCodec.decode(Uri.base.toString())
                : null),
    );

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

    if (activeSharedCard.value != null) {
      return SharedCalmCardScreen(
        result: activeSharedCard.value!,
        onClose: () => activeSharedCard.value = null,
      );
    }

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

    Future<void> handleOpenPastedCard() async {
      final controller = TextEditingController();
      final pasted = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          scrollable: true,
          title: const Text('Open a friend calm card'),
          content: SingleChildScrollView(
            child: TextField(
              controller: controller,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Paste shared link or message',
                hintText: 'https://.../#/card?v=1&d=...',
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(controller.text),
              child: const Text('View Card'),
            ),
          ],
        ),
      );
      controller.dispose();
      if (pasted != null && pasted.trim().isNotEmpty) {
        activeSharedCard.value = SharedCalmCardCodec.decode(pasted);
      }
    }

    Future<void> handleShare(GoalLatestState state) async {
      final card = SharedCalmCard.fromGoalState(
        goal: state.goal,
        latestCheckIn: state.latestCheckIn,
        settledRhythm: state.settlement.settledTier,
      );
      final base = shareBaseUri ?? Uri.parse('https://accountability.refuge.app/');
      final shareUri = SharedCalmCardCodec.buildShareUri(baseUri: base, card: card);
      final isSolo = state.goal.visibility == GoalVisibility.solo;

      final choice = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          scrollable: true,
          title: Text(isSolo ? 'Share a Solo goal?' : 'Preview Calm Card'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(card.goalTitle, style: Theme.of(dialogContext).textTheme.titleMedium),
                const SizedBox(height: 6),
                Text('Status: ${card.statusLabel}'),
                Text('Rhythm: ${card.rhythmLabel}'),
                const SizedBox(height: 12),
                Text(
                  'Anyone with this link can read this snapshot, and it does not update '
                  'automatically. Private notes and raw reactions are never included.',
                  style: Theme.of(dialogContext).textTheme.bodySmall,
                ),
                if (isSolo) ...[
                  const SizedBox(height: 8),
                  Text(
                    'This goal is currently marked Solo. Confirm below to share it anyway.',
                    style: Theme.of(dialogContext).textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.of(dialogContext).pop('text'),
              child: const Text('Copy Text'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop('link'),
              child: const Text('Share Calm Update'),
            ),
          ],
        ),
      );

      if (choice == null) {
        return;
      }

      final payload = choice == 'text'
          ? card.toReadableText()
          : card.toReadableText(shareUri: shareUri);
      await onShareSummary(payload);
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
      appBar: AppBar(
        title: const Text('Calm New Year Goals'),
        actions: [
          TextButton(
            onPressed: () => unawaited(handleOpenPastedCard()),
            child: const Text('Open Card'),
          ),
        ],
      ),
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
                          handleCheckIn(state.goal, status: status, privateNote: privateNote),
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
