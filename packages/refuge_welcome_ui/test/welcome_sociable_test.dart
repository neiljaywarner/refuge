import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_welcome_ui/refuge_welcome_ui.dart';

class _MemoryProfiles {
  final Map<String, String> profiles = {};
  int skips = 0;

  void save({required String displayName, String? affiliation}) {
    if (affiliation != null) profiles[displayName] = affiliation;
  }
}

Widget _host(_MemoryProfiles store) => MaterialApp(
  home: Builder(
    builder: (context) => Scaffold(
      body: Column(
        children: [
          Expanded(
            child: RefugeFirstVisitWelcomeCard(
              onSave: ({required displayName, affiliation}) {
                store.save(displayName: displayName, affiliation: affiliation);
                showDialog<void>(
                  context: context,
                  builder: (_) => ExperimentalPreviewDialog(
                    entries: experimentalPreviewEntries(videoCalls: true),
                  ),
                );
              },
              onSkip: () => store.skips++,
              enableFellowshipAffiliationField: true,
              fellowshipAffiliationOptions: const ['North congregation'],
              fellowshipNonMemberOption: 'Not a member',
            ),
          ),
        ],
      ),
    ),
  ),
);

void main() {
  testWidgets('affiliation sheet, save, and preview dialog work together', (tester) async {
    final store = _MemoryProfiles();
    await tester.pumpWidget(_host(store));

    Future<void> tap(String key) async {
      final finder = find.byKey(Key(key));
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tester.enterText(find.byKey(const Key('first_visit_display_name_field')), 'Taylor');
    await tap('first_visit_save_button');
    expect(
      find.text('Please select which ICOC church you attend, or choose "Not a member".'),
      findsOneWidget,
    );
    expect(store.profiles, isEmpty);

    await tap('first_visit_church_affiliation_field');
    expect(find.text('North congregation'), findsOneWidget);
    // Dismissing the sheet must leave the selection unchanged.
    Navigator.of(tester.element(find.text('North congregation'))).pop();
    await tester.pumpAndSettle();
    expect(store.profiles, isEmpty);

    await tap('first_visit_church_affiliation_field');
    await tester.tap(find.text('Not a member'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('first_visit_validation_error')), findsNothing);

    await tap('first_visit_save_button');
    expect(store.profiles, {'Taylor': 'Not a member'});
    expect(find.byType(ExperimentalPreviewDialog), findsOneWidget);
    expect(find.text('Screen share'), findsOneWidget);

    await tap('experimental_preview_ok');
    expect(find.byType(ExperimentalPreviewDialog), findsNothing);

    await tap('first_visit_save_button');
    expect(find.byType(ExperimentalPreviewDialog), findsNothing);
    expect(store.skips, 0);
  });

  testWidgets('skip works once without requiring a name or affiliation', (tester) async {
    final store = _MemoryProfiles();
    await tester.pumpWidget(_host(store));
    final skip = find.byKey(const Key('first_visit_skip_button'));
    await tester.ensureVisible(skip);
    await tester.tap(skip);
    await tester.pumpAndSettle();
    await tester.tap(skip);
    await tester.pumpAndSettle();
    expect(store.skips, 1);
    expect(store.profiles, isEmpty);
  });
}
