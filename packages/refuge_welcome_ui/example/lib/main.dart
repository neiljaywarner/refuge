import 'package:flutter/material.dart';
import 'package:refuge_welcome_ui/refuge_welcome_ui.dart';

/// In-memory profile used by the standalone example.
class ExampleProfile {
  String? displayName;
  String? affiliation;
  bool skipped = false;
  bool done = false;
}

void main() => runApp(WelcomeExampleApp());

class WelcomeExampleApp extends StatefulWidget {
  WelcomeExampleApp({super.key, ExampleProfile? profile}) : profile = profile ?? ExampleProfile();

  final ExampleProfile profile;

  @override
  State<WelcomeExampleApp> createState() => _WelcomeExampleAppState();
}

class _WelcomeExampleAppState extends State<WelcomeExampleApp> {
  ExampleProfile get _profile => widget.profile;

  void _save({required String displayName, String? affiliation}) => setState(() {
    _profile.displayName = displayName;
    _profile.affiliation = affiliation;
    _profile.done = true;
  });

  void _skip() => setState(() {
    _profile.skipped = true;
    _profile.done = true;
  });

  void _reset() => setState(() {
    _profile
      ..displayName = null
      ..affiliation = null
      ..skipped = false
      ..done = false;
  });

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Builder(
      builder: (context) {
        if (!_profile.done) {
          return RefugeFirstVisitWelcomeCard(
            onSave: _save,
            onSkip: _skip,
            enableFellowshipAffiliationField: true,
            fellowshipAffiliationPrompt: 'Choose a congregation',
            fellowshipAffiliationOptions: const ['North congregation', 'South congregation'],
            fellowshipNonMemberOption: 'Not a member',
          );
        }
        final name = _profile.displayName;
        final affiliation = _profile.affiliation;
        return Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: .min,
              children: [
                Text(
                  name == null ? 'Welcome, guest' : 'Welcome, $name',
                  key: const Key('example_greeting'),
                ),
                if (affiliation != null) Text(affiliation, key: const Key('example_affiliation')),
                FilledButton(
                  key: const Key('example_preview_button'),
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => ExperimentalPreviewDialog(
                      entries: experimentalPreviewEntries(videoCalls: true),
                    ),
                  ),
                  child: const Text('Show preview'),
                ),
                TextButton(
                  key: const Key('example_reset_button'),
                  onPressed: _reset,
                  child: const Text('Start again'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
