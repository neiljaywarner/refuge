// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_accountability_ui/refuge_accountability_ui.dart';
import 'package:refuge_accountability_ui_example/main.dart';

/// Sociable UI coverage: real opt-in, goal form, and check-in card together.
void main() {
  testWidgets('real UI collaborators complete opt-in, goal, check-in, and grace', (tester) async {
    await tester.pumpWidget(const UiExampleApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Enable Accountability'));
    await tester.pumpAndSettle();
    expect(find.byType(RefugeGoalCreateForm), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Quiet reading');
    await tester.ensureVisible(find.text('Add Goal'));
    await tester.tap(find.text('Add Goal'));
    await tester.pumpAndSettle();
    expect(find.byType(RefugeCheckInCard), findsOneWidget);

    await tester.ensureVisible(find.text('Showing Up'));
    await tester.tap(find.text('Showing Up'));
    await tester.pumpAndSettle();
    expect(find.text('Check-in saved.'), findsOneWidget);

    await tester.ensureVisible(find.text('Need Grace'));
    await tester.tap(find.text('Need Grace'));
    await tester.pumpAndSettle();
    expect(find.text('Grace logged. Fresh start tomorrow.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
