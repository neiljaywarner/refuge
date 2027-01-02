import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_directory_ui/refuge_directory_ui.dart';

const _organizer = RefugeDirectoryMember(
  name: 'Dr. David M. (Organizer)',
  role: 'Community Organizer',
  bio: 'Calm gatherings.',
  affiliation: 'North Circle',
  isAffiliated: true,
  comfortBadges: ['Clear expectations'],
);
const _visitor = RefugeDirectoryMember(
  name: 'Sarah K.',
  role: 'Member',
  bio: 'Quiet study.',
  affiliation: 'Visitor',
  isAffiliated: false,
  comfortBadges: ['Sensory Sensitive'],
);

const _affiliation = RefugeAffiliationConfig(
  enabled: true,
  prompt: 'Which circle?',
  options: ['North Circle'],
  nonMemberOption: 'Visitor',
  requiredError: 'Pick a circle.',
);

Finder _card(RefugeDirectoryMember member) => find.byWidgetPredicate(
  (widget) => widget is RefugeMemberProfileCard && widget.member == member,
);

Finder _key(String key) => find.byKey(Key(key));

/// Real widget state around a fake I/O call.
class _Host extends HookWidget {
  const _Host({required this.load, this.tapped});

  final Future<List<RefugeDirectoryMember>> Function() load;
  final List<String>? tapped;

  @override
  Widget build(BuildContext context) {
    final attempt = useState(0);
    final result = useFuture(useMemoized(load, [attempt.value]), preserveState: false);
    return RefugeDirectoryView<RefugeDirectoryMember>(
      members: result.data ?? const [],
      isLoading: result.connectionState == .waiting,
      hasError: result.hasError,
      onRetry: () => attempt.value++,
      onBack: () => tapped?.add('back'),
      onMemberTap: (member) => tapped?.add('open ${member.name}'),
      onMessageMember: (member) => tapped?.add('message ${member.name}'),
    );
  }
}

Future<void> _pumpDirectory(
  WidgetTester tester,
  Future<List<RefugeDirectoryMember>> Function() load, {
  List<String>? tapped,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: _Host(load: load, tapped: tapped),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openForm(
  WidgetTester tester, {
  required RefugeProfileDraft initial,
  required ValueChanged<RefugeProfileDraft> onSave,
  Future<void> Function()? onSignOut,
  double textScale = 1,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: .linear(textScale)),
        child: child!,
      ),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => RefugeProfileEditForm(
              initial: initial,
              isSignedIn: true,
              displayName: 'Community Member',
              avatar: const CircleAvatar(),
              affiliation: _affiliation,
              onSave: onSave,
              onSignOut: onSignOut,
            ),
          ),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  group('unit: RefugeDirectoryMember', () {
    test('initials skip honorifics and parenthesized notes', () {
      expect(_organizer.initials, 'DM');
      expect(_visitor.initials, 'SK');
    });

    test('matches name, affiliation, and badges without regard to case', () {
      expect(_organizer.matches(''), isTrue);
      expect(_organizer.matches('david'), isTrue);
      expect(_organizer.matches('NORTH'), isTrue);
      expect(_visitor.matches('sensory'), isTrue);
      expect(_visitor.matches('organizer'), isFalse);
    });
  });

  group('RefugeDirectoryView', () {
    testWidgets('lists members and routes card and message taps', (tester) async {
      final tapped = <String>[];
      await _pumpDirectory(tester, () async => [_organizer, _visitor], tapped: tapped);

      await tester.tap(_card(_visitor));
      await tester.tap(_key('message_member_button_Sarah K.'));
      await tester.tap(_key('members_directory_back_button'));

      expect(_card(_organizer), findsOneWidget);
      expect(tapped, ['open Sarah K.', 'message Sarah K.', 'back']);
    });

    testWidgets('search narrows the list, explains no match, and clears', (tester) async {
      await _pumpDirectory(tester, () async => [_organizer, _visitor]);

      await tester.enterText(_key('members_directory_search_field'), 'sarah');
      await tester.pump();
      expect(_card(_visitor), findsOneWidget);
      expect(_card(_organizer), findsNothing);

      await tester.enterText(_key('members_directory_search_field'), 'zzz');
      await tester.pump();
      expect(find.text('No members match "zzz"'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.clear_rounded));
      await tester.pump();
      expect(_card(_organizer), findsOneWidget);
    });

    testWidgets('filter chips narrow to affiliated and organizers', (tester) async {
      await _pumpDirectory(tester, () async => [_organizer, _visitor]);

      for (final chip in ['Affiliated', 'Organizers']) {
        await tester.tap(find.widgetWithText(ChoiceChip, chip));
        await tester.pump();
        expect(_card(_organizer), findsOneWidget);
        expect(_card(_visitor), findsNothing);
      }

      await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
      await tester.pump();
      expect(_card(_visitor), findsOneWidget);
    });

    testWidgets('shows progress while the first load is pending', (tester) async {
      final pending = Completer<List<RefugeDirectoryMember>>();
      await tester.pumpWidget(MaterialApp(home: _Host(load: () => pending.future)));
      expect(_key('members_directory_loading'), findsOneWidget);
      expect(_key('members_directory_empty_state'), findsNothing);

      pending.complete(const []);
      await tester.pumpAndSettle();
      expect(find.text('No members to show yet'), findsOneWidget);
    });

    testWidgets('a failed load explains itself and retry recovers', (tester) async {
      var attempts = 0;
      await _pumpDirectory(tester, () async {
        if (attempts++ == 0) throw StateError('permission-denied');
        return [_visitor];
      });
      expect(_key('members_directory_error_state'), findsOneWidget);
      expect(_key('members_directory_empty_state'), findsNothing);
      expect(find.textContaining('permission-denied'), findsNothing);

      await tester.tap(_key('members_directory_retry_button'));
      await tester.pumpAndSettle();
      expect(_key('members_directory_error_state'), findsNothing);
      expect(_card(_visitor), findsOneWidget);
    });

    testWidgets('keeps members already available below the error', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: RefugeDirectoryView<RefugeDirectoryMember>(
            members: const [_visitor],
            hasError: true,
            onBack: () {},
            onMemberTap: (_) {},
          ),
        ),
      );

      expect(_key('members_directory_error_state'), findsOneWidget);
      expect(_card(_visitor), findsOneWidget);
    });

    testWidgets('list and error state fit a narrow screen at 2.0x text', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await _pumpDirectory(tester, () async => [_organizer]);
      expect(_card(_organizer), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await _pumpDirectory(tester, () async => throw StateError('offline'));
      expect(_key('members_directory_error_state'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('RefugeProfileEditForm', () {
    testWidgets('saves trimmed edits and closes', (tester) async {
      RefugeProfileDraft? saved;
      await _openForm(
        tester,
        initial: const RefugeProfileDraft(firstName: 'Community', affiliation: 'Visitor'),
        onSave: (draft) => saved = draft,
      );

      await tester.enterText(_key('profile_display_name_field'), '  Sarah ');
      await tester.enterText(_key('profile_bio_field'), 'Hello');
      await tester.tap(_key('profile_save_sign_in_button'));
      await tester.pumpAndSettle();

      expect(saved?.firstName, 'Sarah');
      expect(saved?.bio, 'Hello');
      expect(saved?.affiliation, 'Visitor');
      expect(find.byType(RefugeProfileEditForm), findsNothing);
    });

    testWidgets('requires an affiliation until one is chosen', (tester) async {
      var saves = 0;
      await _openForm(tester, initial: const RefugeProfileDraft(), onSave: (_) => saves++);

      await tester.tap(_key('profile_save_sign_in_button'));
      await tester.pump();
      expect(find.text('Pick a circle.'), findsOneWidget);
      expect(saves, 0);

      await tester.tap(_key('profile_church_dropdown_trigger_button'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('North Circle').last);
      await tester.pumpAndSettle();
      await tester.tap(_key('profile_save_sign_in_button'));
      await tester.pumpAndSettle();
      expect(saves, 1);
    });

    testWidgets('stacks actions at 2.0x and signs out', (tester) async {
      var signedOut = false;
      await _openForm(
        tester,
        initial: const RefugeProfileDraft(),
        onSave: (_) {},
        onSignOut: () async => signedOut = true,
        textScale: 2,
      );
      expect(_key('profile_sheet_scroll'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(_key('profile_sign_out_button'));
      await tester.pumpAndSettle();
      await tester.tap(_key('profile_sign_out_button'));
      await tester.pumpAndSettle();

      expect(signedOut, isTrue);
      expect(find.byType(RefugeProfileEditForm), findsNothing);
    });
  });

  group('RefugeWelcomeCard', () {
    testWidgets('validates name and affiliation, then saves once', (tester) async {
      final saved = <(String, String?)>[];
      await tester.pumpWidget(
        MaterialApp(
          home: RefugeWelcomeCard(
            affiliation: _affiliation,
            onSave: (name, affiliation) => saved.add((name, affiliation)),
            onSkip: () {},
          ),
        ),
      );

      await tester.tap(_key('first_visit_save_button'));
      await tester.pump();
      expect(_key('first_visit_validation_error'), findsOneWidget);

      await tester.enterText(_key('first_visit_display_name_field'), 'Sarah');
      await tester.tap(_key('first_visit_save_button'));
      await tester.pump();
      expect(find.text('Pick a circle.'), findsOneWidget);

      await tester.tap(_key('first_visit_church_affiliation_field'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Visitor'));
      await tester.pumpAndSettle();
      await tester.tap(_key('first_visit_save_button'));
      await tester.pump();

      expect(saved, [('Sarah', 'Visitor')]);
      expect(tester.widget<FilledButton>(_key('first_visit_save_button')).onPressed, isNotNull);
    });

    testWidgets('a failed save leaves Save and Skip available', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: RefugeWelcomeCard(
            affiliation: _affiliation,
            onSave: (_, _) => throw StateError('save failed'),
            onSkip: () {},
          ),
        ),
      );

      await tester.enterText(_key('first_visit_display_name_field'), 'Sarah');
      await tester.tap(_key('first_visit_church_affiliation_field'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Visitor'));
      await tester.pumpAndSettle();
      await tester.tap(_key('first_visit_save_button'));
      await tester.pump();

      expect(tester.takeException(), isStateError);
      expect(tester.widget<FilledButton>(_key('first_visit_save_button')).onPressed, isNotNull);
      expect(tester.widget<OutlinedButton>(_key('first_visit_skip_button')).onPressed, isNotNull);
    });

    testWidgets('skip needs no fields', (tester) async {
      var skips = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: RefugeWelcomeCard(
            affiliation: _affiliation,
            onSave: (_, _) {},
            onSkip: () => skips++,
          ),
        ),
      );

      await tester.tap(_key('first_visit_skip_button'));
      expect(skips, 1);
    });
  });
}
