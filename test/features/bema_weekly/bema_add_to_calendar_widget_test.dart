import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/features/bema_weekly/bema_this_week_card.dart';
import 'package:refuge4serverpod/src/features/bema_weekly/bema_weekly_study.dart';
import 'package:refuge4serverpod/src/features/branding/domain/community_brand_config.dart';
import 'package:refuge4serverpod/src/features/branding/presentation/brand_config_provider.dart';
import 'package:refuge4serverpod/src/features/reflections/data/local_post_repository.dart';
import 'package:refuge4serverpod/src/features/reflections/data/post_repository.dart';
import 'package:refuge4serverpod/src/home_screen.dart';

void main() {
  testWidgets('bema This Week card shows Add to calendar and the export options', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BemaThisWeekCard(
            study: bemaEpisode184,
            primaryColor: const Color(0xFF2EA4F9),
            isContrast: false,
            showCalendarDate: true,
            calendarNow: DateTime.utc(2026, 11, 28, 19, 19),
            weeklyPostAppUrl: 'https://bemademo.web.app/#bema-week-184',
            onJoinCall: () {},
            onOpenDiscussion: () {},
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('bema_weekly_add_to_calendar')), findsOneWidget);
    expect(find.text('Add to calendar'), findsOneWidget);

    await tester.tap(find.byKey(const Key('bema_weekly_add_to_calendar')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('bema_calendar_google')), findsOneWidget);
    expect(find.byKey(const Key('bema_calendar_ics')), findsOneWidget);
    expect(find.text('Google Calendar'), findsOneWidget);
    expect(find.text('Download calendar file (.ics)'), findsOneWidget);
  });

  testWidgets('belong brand card does not render Add to calendar', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BemaThisWeekCard(
            study: bemaEpisode184,
            primaryColor: const Color(0xFF2E6B56),
            isContrast: false,
            showCalendarDate: false,
            onJoinCall: () {},
            onOpenDiscussion: () {},
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('bema_weekly_add_to_calendar')), findsNothing);
    expect(find.text('Add to calendar'), findsNothing);
  });

  testWidgets('belong home feed does not show Add to calendar on the weekly card', (tester) async {
    final repository = LocalPostRepository(isDevMode: false);
    await repository.getPosts(spaceKey: 'study');
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 1400);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          communityBrandConfigProvider.overrideWithValue(const CommunityBrandConfig.belong()),
          postRepositoryProvider.overrideWithValue(repository),
          appFlavorProvider.overrideWithValue(AppFlavor.dev),
        ],
        child: MaterialApp(
          theme: ThemeData.light(),
          home: RefugeHomeScreen(repository: repository, initialSpace: 'study'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('bema_weekly_add_to_calendar')), findsNothing);
  });
}
