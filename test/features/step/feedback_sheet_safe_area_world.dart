import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge4serverpod/src/core/presentation/system_insets.dart';
import 'package:refuge4serverpod/src/features/feedback/data/feature_voting_repository.dart';
import 'package:refuge4serverpod/src/features/feedback/data/vote_storage_service.dart';
import 'package:refuge4serverpod/src/features/feedback/presentation/refuge_feedback_and_voting_sheet.dart';
import 'package:refuge4serverpod/src/features/navigation/presentation/belong_bottom_nav_bar.dart';

/// In-memory Feature Votes harness for the safe-area Gherkin scenarios.
///
/// Tallies stay on [BackendTarget.inMemory], so the sheet never opens
/// PowerSync, Firebase, or a network vote write.
class FeedbackSheetSafeAreaWorld {
  const FeedbackSheetSafeAreaWorld._();

  static const Size phoneSize = Size(400, 800);

  static Future<void> openVotingSheet(
    WidgetTester tester, {
    required double paddingBottom,
    required double viewPaddingBottom,
    double viewInsetsBottom = 0,
  }) async {
    VoteStorageService.instance.clear();
    tester.view.physicalSize = phoneSize;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(VoteStorageService.instance.clear);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [featureVotingBackendTargetProvider.overrideWithValue(.inMemory)],
        child: MaterialApp(
          builder: (context, child) {
            final media = MediaQuery.of(context);
            return MediaQuery(
              data: media.copyWith(
                padding: media.padding.copyWith(top: 24, bottom: paddingBottom),
                viewPadding: media.viewPadding.copyWith(top: 24, bottom: viewPaddingBottom),
                viewInsets: media.viewInsets.copyWith(bottom: viewInsetsBottom),
              ),
              child: child!,
            );
          },
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => RefugeFeedbackAndVotingSheet.show(context),
                child: const Text('Open sheet'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open sheet'));
    await tester.pumpAndSettle();
  }

  static Future<void> showHomeWithSystemBar(
    WidgetTester tester, {
    required double systemBar,
  }) async {
    tester.view.physicalSize = phoneSize;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          builder: (context, child) {
            final media = MediaQuery.of(context);
            return MediaQuery(
              data: SystemInsets.repairPadding(
                media.copyWith(
                  padding: media.padding.copyWith(bottom: 0),
                  viewPadding: media.viewPadding.copyWith(bottom: systemBar),
                ),
              ),
              child: child!,
            );
          },
          home: Scaffold(
            body: const SafeArea(top: false, child: SizedBox(key: Key('home_body'), height: 20)),
            bottomNavigationBar: BelongBottomNavBar(
              currentTab: .home,
              isContrast: false,
              onSelectTab: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  static Padding sheetInset(WidgetTester tester) =>
      tester.widget<Padding>(find.byKey(SystemBottomInset.insetKey));
}
