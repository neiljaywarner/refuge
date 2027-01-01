// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:refuge_accountability_ui_example/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('UI example covers opt-in, goal creation, check-in, and grace day', (tester) async {
    await tester.pumpWidget(const UiExampleApp());
    await tester.pumpAndSettle();

    expect(find.text('Enable Accountability'), findsOneWidget);
    await tester.tap(find.text('Enable Accountability'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'Morning stretch');
    await tester.ensureVisible(find.text('Add Goal'));
    await tester.tap(find.text('Add Goal'));
    await tester.pumpAndSettle();
    expect(find.text('Morning stretch'), findsOneWidget);

    await tester.ensureVisible(find.text('On Track'));
    await tester.tap(find.text('On Track'));
    await tester.pumpAndSettle();
    expect(find.text('Check-in saved.'), findsOneWidget);

    await tester.ensureVisible(find.text('Need Grace'));
    await tester.tap(find.text('Need Grace'));
    await tester.pumpAndSettle();
    expect(find.text('Grace logged. Fresh start tomorrow.'), findsOneWidget);
  });
}
