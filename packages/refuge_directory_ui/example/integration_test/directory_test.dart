import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:refuge_directory_ui/refuge_directory_ui.dart';
import 'package:refuge_directory_ui_example/main.dart';

Finder _key(String key) => find.byKey(Key(key));

class _FailsOnce extends SampleDirectorySource {
  _FailsOnce();

  var _calls = 0;

  @override
  Future<List<RefugeDirectoryMember>> load() async =>
      _calls++ == 0 ? throw StateError('offline') : sampleMembers;
}

Future<void> _launch(
  WidgetTester tester, {
  SampleDirectorySource source = const SampleDirectorySource(),
  double? textScale,
}) async {
  await tester.pumpWidget(ExampleApp(source: source, showWelcome: false, textScale: textScale));
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('member list shows the sample members', (tester) async {
    await _launch(tester);

    expect(_key('dev_member_card_david_m_'), findsOneWidget);
    expect(_key('dev_member_card_sarah_k_'), findsOneWidget);
  });

  testWidgets('search and filter narrow the list', (tester) async {
    await _launch(tester);

    await tester.enterText(_key('members_directory_search_field'), 'sarah');
    await tester.pumpAndSettle();
    expect(_key('dev_member_card_david_m_'), findsNothing);

    await tester.enterText(_key('members_directory_search_field'), '');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Organizers'));
    await tester.pumpAndSettle();
    expect(_key('dev_member_card_david_m_'), findsOneWidget);
    expect(_key('dev_member_card_sarah_k_'), findsNothing);
  });

  testWidgets('profile edit updates the community card', (tester) async {
    await _launch(tester);

    await tester.tap(_key('members_edit_profile_button'));
    await tester.pumpAndSettle();
    await tester.enterText(_key('profile_display_name_field'), 'Fellow');
    await tester.tap(_key('profile_save_sign_in_button'));
    await tester.pumpAndSettle();

    expect(find.text('Fellow Member'), findsOneWidget);
  });

  testWidgets('error state offers a retry that recovers', (tester) async {
    await _launch(tester, source: _FailsOnce());
    expect(_key('members_directory_error_state'), findsOneWidget);

    await tester.tap(_key('members_directory_retry_button'));
    await tester.pumpAndSettle();

    expect(_key('dev_member_card_sarah_k_'), findsOneWidget);
  });

  testWidgets('list and profile form work at 2.0x font scale', (tester) async {
    await _launch(tester, textScale: 2);
    expect(tester.takeException(), isNull);

    await tester.tap(_key('members_edit_profile_button'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(_key('profile_save_sign_in_button'));
    await tester.pumpAndSettle();
    await tester.tap(_key('profile_save_sign_in_button'));
    await tester.pumpAndSettle();

    expect(find.byType(RefugeProfileEditForm), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
