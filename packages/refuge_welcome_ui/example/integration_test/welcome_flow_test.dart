import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:refuge_welcome_ui/refuge_welcome_ui.dart';
import 'package:refuge_welcome_ui_example/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('save, preview, and skip flows run in the standalone app', (tester) async {
    final profile = ExampleProfile();
    await tester.pumpWidget(WelcomeExampleApp(profile: profile));
    await tester.pumpAndSettle();

    Future<void> tap(String key) async {
      final finder = find.byKey(Key(key));
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap('first_visit_save_button');
    expect(find.byKey(const Key('first_visit_validation_error')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('first_visit_display_name_field')), '  Jordan  ');
    await tap('first_visit_church_affiliation_field');
    await tester.tap(find.text('South congregation'));
    await tester.pumpAndSettle();
    await tap('first_visit_save_button');

    expect(profile.displayName, 'Jordan');
    expect(profile.affiliation, 'South congregation');
    expect(find.text('Welcome, Jordan'), findsOneWidget);
    expect(find.text('South congregation'), findsOneWidget);

    await tap('example_preview_button');
    expect(find.byType(ExperimentalPreviewDialog), findsOneWidget);
    expect(find.text('Video calls'), findsOneWidget);
    await tap('experimental_preview_ok');
    expect(find.byType(ExperimentalPreviewDialog), findsNothing);

    await tap('example_reset_button');
    await tap('first_visit_skip_button');
    expect(profile.skipped, isTrue);
    expect(profile.displayName, isNull);
    expect(find.text('Welcome, guest'), findsOneWidget);
  });
}
