import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:refuge_accountability_core/refuge_accountability_core.dart';
import 'package:refuge_accountability_storage/refuge_accountability_storage.dart';
import 'package:refuge_accountability_storage_example/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('storage example persists opt-in, goal, and grace check-in across restart', (
    tester,
  ) async {
    final dir = await Directory.systemTemp.createTemp('storage-example-it-');
    addTearDown(() async {
      if (dir.existsSync()) {
        await dir.delete(recursive: true);
      }
    });
    final path = '${dir.path}/example.db';

    final repo = await PowerSyncAccountabilityRepository.open(path: path);
    await tester.pumpWidget(StorageExampleApp(repository: repo));
    await tester.pumpAndSettle();
    expect(find.textContaining('Opt-in is off'), findsOneWidget);

    await tester.tap(find.text('Enable and save grace check-in'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Enabled, 1 goal'), findsOneWidget);
    await repo.close();

    final reopened = await PowerSyncAccountabilityRepository.open(path: path);
    addTearDown(reopened.close);
    expect(await reopened.isModuleEnabled(), isTrue);
    final states = await reopened.readLatestStates();
    expect(states, hasLength(1));
    expect(states.single.goal.title, 'Storage example walk');
    expect(states.single.latestCheckIn?.status, CheckInStatus.needGrace);
    expect(states.single.latestCheckIn?.privateNote, 'Private note stays local');

    await tester.pumpWidget(StorageExampleApp(repository: reopened));
    await tester.pumpAndSettle();
    expect(find.textContaining('Enabled, 1 goal'), findsOneWidget);
  });
}
