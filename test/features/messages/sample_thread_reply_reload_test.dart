import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:powersync/powersync.dart';
import 'package:refuge4serverpod/src/core/sync/saved_posts_sync_schema.dart';
import 'package:refuge4serverpod/src/features/auth/domain/preprod_demo_account.dart';
import 'package:refuge4serverpod/src/features/messages/data/powersync_direct_message_store.dart';
import 'package:refuge4serverpod/src/features/messages/presentation/refuge_messages_view.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late PowerSyncDatabase database;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('dm-widget-');
    database = PowerSyncDatabase(schema: refugeSyncSchemaFor(), path: '${tempDir.path}/dm.db');
    await database.initialize();
    bindDirectMessagesDatabase(database);
    preProdDemoSessionStore.start(const PreProdDemoSession(token: 'demo'));
  });

  tearDown(() async {
    preProdDemoSessionStore.clear();
    resetDirectMessagesDatabase();
    await database.close();
    await tempDir.delete(recursive: true);
  });

  testWidgets('a Marty thread reply is still there after the view reloads', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> openWelcomeThread() async {
      await tester.pumpWidget(const ProviderScope(child: MaterialApp(home: RefugeMessagesView())));
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('thread-thread-welcome')));
      await tester.pumpAndSettle();
    }

    await openWelcomeThread();
    await tester.enterText(find.byKey(const Key('reply-message-field')), 'Phone check DM');
    await tester.tap(find.byKey(const Key('send-reply-button')));
    await tester.pumpAndSettle();
    expect(find.text('Phone check DM'), findsOneWidget);
    final rows = await tester.runAsync(
      () => database.getAll('SELECT id, sender_id FROM direct_messages'),
    );
    expect(rows, hasLength(1));
    expect(rows!.single['sender_id'], 'demo-preprod-member');

    // Reload: drop the widget tree and open the thread again.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await openWelcomeThread();
    expect(find.text('Phone check DM'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
