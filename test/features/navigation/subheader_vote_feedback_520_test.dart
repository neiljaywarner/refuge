import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/main.dart';
import 'package:refuge4serverpod/src/features/navigation/presentation/large_font_home_layout.dart';

/// #1050: at 520px web content width, a long space title at text scale 1.3 must
/// not push Vote & Feedback past the viewport where taps are ignored.
void main() {
  testWidgets(
    'Vote & Feedback stays on-screen at 520px with a long space title (#1050)',
    (tester) async {
      const viewport = Size(520, 844);
      tester.view.physicalSize = viewport;
      tester.view.devicePixelRatio = 1;
      final dispatcher = tester.platformDispatcher;
      dispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(() {
        dispatcher.clearTextScaleFactorTestValue();
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final overflows = <FlutterErrorDetails>[];
      final previousOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('overflowed')) {
          overflows.add(details);
          return;
        }
        previousOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = previousOnError);

      await tester.pumpWidget(RefugeApp(repository: LocalPostRepository()));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('subnav_spaces_tab')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('space_tile_start_here')));
      await tester.pumpAndSettle();

      expect(
        find.text(thisSpaceSectionLabel('Start Here & Introduce Yourself')),
        findsWidgets,
      );

      final voteFinder = find.byKey(
        const Key('open_feedback_and_voting_button'),
      );
      expect(voteFinder, findsOneWidget);
      final voteRect = tester.getRect(voteFinder);
      expect(voteRect.left, greaterThanOrEqualTo(0));
      expect(voteRect.right, lessThanOrEqualTo(viewport.width));
      expect(voteRect.width, greaterThan(40));

      await tester.tap(voteFinder);
      await tester.pumpAndSettle();
      expect(find.text('Belong Roadmap & Feedback'), findsOneWidget);
      expect(overflows, isEmpty);
    },
  );
}
