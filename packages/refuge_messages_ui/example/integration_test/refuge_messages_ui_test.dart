import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:refuge_messages_ui_example/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('inbox, thread, send, and arrival banner', (tester) async {
    await tester.pumpWidget(const ExampleApp());
    await tester.pumpAndSettle();
    expect(find.text('Direct Messages'), findsOneWidget);
    expect(find.text('Sarah K.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('thread-quiet-evening')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('direct_message_timestamp_hello')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('reply-message-field')), 'I will be there.');
    await tester.tap(find.byKey(const Key('send-reply-button')));
    await tester.pumpAndSettle();
    expect(find.text('I will be there.'), findsOneWidget);
    expect(find.byType(MaterialBanner), findsOneWidget);

    await tester.tap(find.text('Dismiss'));
    await tester.pumpAndSettle();
    expect(find.byType(MaterialBanner), findsNothing);
  });

  testWidgets('inbox and thread at 2.0x text scale', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const ExampleApp());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('thread-quiet-evening')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reply-message-field')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
