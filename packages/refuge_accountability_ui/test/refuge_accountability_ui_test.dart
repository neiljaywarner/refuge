import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_accountability_core/refuge_accountability_core.dart';
import 'package:refuge_accountability_ui/refuge_accountability_ui.dart';

Widget _wrapNarrow2x(Widget child) => MaterialApp(
  theme: RefugeAccountabilityTheme.light(),
  home: MediaQuery(
    data: const MediaQueryData(size: Size(320, 640), textScaler: TextScaler.linear(2.0)),
    child: child,
  ),
);

void main() {
  testWidgets('Opt-in screen keeps module off until enabled and fits at 2.0x text scale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var enabled = false;
    await tester.pumpWidget(
      _wrapNarrow2x(RefugeAccountabilityOptInScreen(onEnable: () => enabled = true)),
    );
    await tester.pumpAndSettle();

    expect(enabled, isFalse);
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.text('Enable Accountability'));
    await tester.tap(find.text('Enable Accountability'));
    await tester.pumpAndSettle();

    expect(enabled, isTrue);
  });

  testWidgets('Goal create form rejects blank title, defaults Gentle & Solo, and fits at 2.0x', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    String? createdTitle;
    RhythmTier? createdRhythm;
    GoalVisibility? createdVisibility;

    await tester.pumpWidget(
      _wrapNarrow2x(
        Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: RefugeGoalCreateForm(
              onCreate:
                  ({
                    required String title,
                    required RhythmTier rhythm,
                    required GoalVisibility visibility,
                  }) {
                    createdTitle = title;
                    createdRhythm = rhythm;
                    createdVisibility = visibility;
                  },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Only Solo and With a Friend visibility choices exist.
    expect(find.byType(ChoiceChip), findsNWidgets(2));
    expect(find.text('Solo'), findsOneWidget);
    expect(find.text('With a Friend'), findsOneWidget);

    // Blank title is rejected.
    await tester.ensureVisible(find.text('Add Goal'));
    await tester.tap(find.text('Add Goal'));
    await tester.pumpAndSettle();
    expect(createdTitle, isNull);
    expect(find.text('Please enter a goal title.'), findsOneWidget);

    // Valid title submits with defaults Gentle & Solo.
    await tester.enterText(find.byType(TextField), '  Read 10 pages  ');
    await tester.ensureVisible(find.text('Add Goal'));
    await tester.tap(find.text('Add Goal'));
    await tester.pumpAndSettle();

    expect(createdTitle, 'Read 10 pages');
    expect(createdRhythm, RhythmTier.gentle);
    expect(createdVisibility, GoalVisibility.solo);
  });

  testWidgets(
    'Check-in card supports one-tap Need Grace message, calibration dial, and 2.0x scale',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final goal = AccountabilityGoal.create(
        title: 'Evening walk',
        visibility: GoalVisibility.withFriend,
      );
      const settlement = RhythmSettlement(
        settledTier: RhythmTier.gentle,
        pendingTier: RhythmTier.steady,
        isSettled: false,
        remainingQuietWindow: Duration(hours: 2),
      );

      CheckInStatus? lastStatus;
      String? lastNote;
      CalibrationSignal? lastSignal;

      await tester.pumpWidget(
        _wrapNarrow2x(
          Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: RefugeCheckInCard(
                goal: goal,
                latestCheckIn: null,
                settlement: settlement,
                onCheckIn: ({required CheckInStatus status, String? privateNote}) {
                  lastStatus = status;
                  lastNote = privateNote;
                },
                onCalibrationSignal: (signal) => lastSignal = signal,
                onShare: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Check-in with private note + Need Grace shows exact calm confirmation.
      await tester.enterText(find.byType(TextField), 'Tired today');
      await tester.ensureVisible(find.text('Need Grace'));
      await tester.tap(find.text('Need Grace'));
      await tester.pumpAndSettle();

      expect(lastStatus, CheckInStatus.needGrace);
      expect(lastNote, 'Tired today');
      expect(find.text('Grace logged. Fresh start tomorrow.'), findsOneWidget);

      // Calibration dial offers More, Just Right, Less.
      expect(find.text('More'), findsOneWidget);
      expect(find.text('Just Right'), findsOneWidget);
      expect(find.text('Less'), findsOneWidget);
      expect(find.text('Rhythm: Gentle (1x/wk)'), findsOneWidget);

      await tester.ensureVisible(find.text('More'));
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      expect(lastSignal, CalibrationSignal.more);
    },
  );

  testWidgets('failed async save keeps the private note and does not show success', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final goal = AccountabilityGoal.create(title: 'Evening walk');
    const settlement = RhythmSettlement(
      settledTier: RhythmTier.gentle,
      pendingTier: RhythmTier.gentle,
      isSettled: true,
      remainingQuietWindow: Duration.zero,
    );
    final save = Completer<void>();

    await tester.pumpWidget(
      _wrapNarrow2x(
        Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: RefugeCheckInCard(
              goal: goal,
              latestCheckIn: null,
              settlement: settlement,
              onCheckIn: ({required CheckInStatus status, String? privateNote}) => save.future,
              onCalibrationSignal: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Keep this note');
    await tester.ensureVisible(find.text('On Track'));
    await tester.tap(find.text('On Track'));
    await tester.pump();
    expect(find.text('Check-in saved.'), findsNothing);
    expect(find.text('Keep this note'), findsOneWidget);

    save.completeError(StateError('save failed'));
    await tester.pumpAndSettle();
    expect(find.text('Check-in saved.'), findsNothing);
    expect(find.text('Could not save check-in. Your note is still here.'), findsOneWidget);
    expect(find.text('Keep this note'), findsOneWidget);
  });
}
