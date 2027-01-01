import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_welcome_ui/refuge_welcome_ui.dart';

void main() {
  group('RefugeFirstVisitWelcomeCard', () {
    testWidgets('validates empty name and saves display name', (tester) async {
      String? savedName;
      String? savedAffiliation;

      await tester.pumpWidget(
        MaterialApp(
          home: RefugeFirstVisitWelcomeCard(
            onSave: ({required displayName, affiliation}) {
              savedName = displayName;
              savedAffiliation = affiliation;
            },
            onSkip: () {},
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('first_visit_save_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('first_visit_validation_error')), findsOneWidget);
      expect(savedName, isNull);

      await tester.enterText(find.byKey(const Key('first_visit_display_name_field')), 'Jordan');
      await tester.tap(find.byKey(const Key('first_visit_save_button')));
      await tester.pumpAndSettle();
      expect(savedName, 'Jordan');
      expect(savedAffiliation, isNull);
    });

    testWidgets('invokes onSkip when Skip for now is tapped', (tester) async {
      var skipped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: RefugeFirstVisitWelcomeCard(
            onSave: ({required displayName, affiliation}) {},
            onSkip: () => skipped = true,
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('first_visit_skip_button')));
      await tester.pumpAndSettle();
      expect(skipped, isTrue);
    });
  });

  group('ExperimentalPreviewDialog', () {
    testWidgets('renders empty state when videoCalls is false', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExperimentalPreviewDialog(entries: experimentalPreviewEntries(videoCalls: false)),
          ),
        ),
      );

      expect(find.text('Experimental features are on'), findsOneWidget);
      expect(
        find.text('This build does not include an extra preview feature yet.'),
        findsOneWidget,
      );
    });

    testWidgets('renders preview entries when videoCalls is true', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExperimentalPreviewDialog(entries: experimentalPreviewEntries(videoCalls: true)),
          ),
        ),
      );

      expect(find.text('Video calls'), findsOneWidget);
      expect(find.text('Screen share'), findsOneWidget);
      expect(find.byKey(const Key('experimental_preview_ok')), findsOneWidget);
    });
  });
}
