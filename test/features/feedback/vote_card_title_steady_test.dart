import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge4serverpod/src/features/feedback/data/vote_storage_service.dart';
import 'package:refuge4serverpod/src/features/feedback/presentation/refuge_feedback_and_voting_sheet.dart';

/// Steps for `vote_card_title_steady.feature` (#1363).
const _title = 'Actually Autistic Events Calendar';
const _button = Key('vote_button_planned-autistic-events');

int _count(WidgetTester tester) {
  final text = tester.widget<Text>(
    find.descendant(of: find.byKey(_button), matching: find.byType(Text)),
  );
  return int.parse(text.data!);
}

Future<TestGesture> _givenVoteList(WidgetTester tester) async {
  VoteStorageService.instance.clear();
  addTearDown(VoteStorageService.instance.clear);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(900, 1600);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    const ProviderScope(
      child: MaterialApp(home: Scaffold(body: RefugeFeedbackAndVotingSheet())),
    ),
  );
  await tester.pumpAndSettle();
  expect(find.text(_title), findsOneWidget);
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  addTearDown(mouse.removePointer);
  return mouse;
}

Future<void> _hoverThumb(WidgetTester tester, TestGesture mouse) async {
  await mouse.moveTo(tester.getCenter(find.byKey(_button)));
  // Longer than the tooltip wait, plus its fade-in.
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('Scenario: Hovering the upvote thumb does not repeat the card title', (tester) async {
    final mouse = await _givenVoteList(tester);

    await _hoverThumb(tester, mouse);

    expect(find.textContaining(_title), findsOneWidget);
  });

  testWidgets('Scenario: Upvoting keeps the card title single while the count goes up', (
    tester,
  ) async {
    final mouse = await _givenVoteList(tester);
    final before = _count(tester);

    await _hoverThumb(tester, mouse);
    await tester.tap(find.byKey(_button), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(find.textContaining(_title), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining(_title), findsOneWidget);
    await tester.pumpAndSettle();

    expect(find.textContaining(_title), findsOneWidget);
    expect(_count(tester), before + 1);
  });

  testWidgets('Scenario: The upvote thumb still tells screen readers which feature it votes for', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _givenVoteList(tester);

    expect(find.bySemanticsLabel('Vote for $_title'), findsOneWidget);
    semantics.dispose();
  });
}
