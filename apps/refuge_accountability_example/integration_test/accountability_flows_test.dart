import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:refuge_accountability_core/refuge_accountability_core.dart';
import 'package:refuge_accountability_example/src/accountability_app.dart';
import 'package:refuge_accountability_example/src/shared_calm_card.dart';
import 'package:refuge_accountability_storage/refuge_accountability_storage.dart';

Future<void> _scrollTo(WidgetTester tester, String text) async {
  await tester.drag(find.byType(ListView), const Offset(0, -280));
  await tester.pumpAndSettle();
  if (find.text(text).evaluate().isEmpty) {
    await tester.drag(find.byType(ListView), const Offset(0, -280));
    await tester.pumpAndSettle();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('example app flows persist across restart and share a calm update', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final dir = await Directory.systemTemp.createTemp('accountability-app-it-');
    addTearDown(() async {
      if (dir.existsSync()) {
        await dir.delete(recursive: true);
      }
    });
    final path = '${dir.path}/app.db';

    final repo = (await tester.runAsync(() => PowerSyncAccountabilityRepository.open(path: path)))!;
    String? shared;
    await tester.pumpWidget(
      RefugeAccountabilityApp(
        repository: repo,
        onShareSummary: (summary) async => shared = summary,
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Enable Accountability'));
    await tester.tap(find.text('Enable Accountability'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'Morning stretch');
    await tester.tap(find.text('With a Friend'));
    await tester.pumpAndSettle();
    await _scrollTo(tester, 'Add Goal');
    await tester.tap(find.text('Add Goal'));
    await tester.pumpAndSettle();
    expect(find.text('Morning stretch'), findsOneWidget);

    await _scrollTo(tester, 'On Track');
    await tester.tap(find.text('On Track'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Need Grace'));
    await tester.pumpAndSettle();
    expect(find.text('Grace logged. Fresh start tomorrow.'), findsOneWidget);

    await _scrollTo(tester, 'Share Calm Update');
    await tester.tap(find.text('Share Calm Update'));
    await tester.pumpAndSettle();
    expect(find.text('Preview Calm Card'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Share Calm Update'));
    await tester.pumpAndSettle();
    expect(shared, isNotNull);
    expect(shared, contains('Morning stretch'));
    expect(shared, contains('Need Grace'));
    expect(shared, contains('#/card?'));

    await tester.runAsync(repo.close);

    final reopened = (await tester.runAsync(
      () => PowerSyncAccountabilityRepository.open(path: path),
    ))!;
    addTearDown(() async {
      await reopened.close();
    });
    final enabled = await tester.runAsync(reopened.isModuleEnabled);
    final states = await tester.runAsync(reopened.readLatestStates);
    expect(enabled, isTrue);
    expect(states, hasLength(1));
    expect(states!.single.goal.title, 'Morning stretch');
    expect(states.single.latestCheckIn?.status, CheckInStatus.needGrace);

    await tester.pumpWidget(RefugeAccountabilityApp(repository: reopened));
    await tester.pumpAndSettle();
    expect(find.text('Morning stretch'), findsOneWidget);
    expect(find.text('Enable Accountability'), findsNothing);
  });

  testWidgets('shared calm card opens read-only without changing local goals', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final dir = await Directory.systemTemp.createTemp('accountability-card-it-');
    addTearDown(() async {
      if (dir.existsSync()) {
        await dir.delete(recursive: true);
      }
    });
    final repo = (await tester.runAsync(
      () => PowerSyncAccountabilityRepository.open(path: '${dir.path}/card.db'),
    ))!;
    addTearDown(() async {
      await repo.close();
    });
    await tester.runAsync(() => repo.setModuleEnabled(enabled: true));
    final goal = AccountabilityGoal.create(
      title: 'Recipient goal',
      visibility: GoalVisibility.withFriend,
    );
    await tester.runAsync(() => repo.createGoal(goal));

    const card = SharedCalmCard(
      goalTitle: 'Friend evening walk',
      statusLabel: 'Need Grace',
      rhythmLabel: 'Gentle (1x/wk)',
    );
    final uri = SharedCalmCardCodec.buildShareUri(
      baseUri: Uri.parse('https://example.org/'),
      card: card,
    );

    await tester.pumpWidget(
      RefugeAccountabilityApp(repository: repo, initialSharedCardInput: uri.toString()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Shared Calm Card'), findsOneWidget);
    expect(find.text('Friend evening walk'), findsOneWidget);
    expect(find.text('Need Grace'), findsOneWidget);
    expect(find.text('Read-only snapshot'), findsOneWidget);

    await tester.tap(find.text('Open My Goals'));
    await tester.pumpAndSettle();
    expect(find.text('Recipient goal'), findsOneWidget);
    final states = await tester.runAsync(repo.readLatestStates);
    expect(states, hasLength(1));
    expect(states!.single.goal.title, 'Recipient goal');
  });
}
