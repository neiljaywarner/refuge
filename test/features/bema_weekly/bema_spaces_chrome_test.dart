import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/constants/app_theme.dart';
import 'package:refuge4serverpod/src/features/branding/domain/community_brand_config.dart';
import 'package:refuge4serverpod/src/features/branding/presentation/brand_config_provider.dart';
import 'package:refuge4serverpod/src/features/fellowship_spaces/domain/fellowship_space.dart';
import 'package:refuge4serverpod/src/features/fellowship_spaces/presentation/belong_spaces_directory_view.dart';
import 'package:refuge4serverpod/src/features/reflections/presentation/reflection_composer.dart';
import 'package:refuge4serverpod/src/features/reflections/presentation/space_navigation_bar.dart';
import 'package:refuge4serverpod/src/features/reflections/presentation/tone_filter_row.dart';
import 'package:refuge4serverpod/src/features/sensory_themes/domain/sensory_mode.dart';

void main() {
  test('brand helpers leave Belong copy in place unless the brand is bema', () {
    expect(kIsBemaBrand, isFalse);
    expect(getBelongSpaceInfo('prayer').title, 'Prayer Sanctuary');
    expect(getBelongSpaceInfo('study').title, 'Weekly Study');
    expect(bemaSpaceTitle('prayer'), 'Prayer');
    expect(bemaFeedSpaces().map((item) => item.slug).toList(), [
      'prayer',
      'study',
      'resources_videos',
    ]);
    expect(
      kPostableBelongSpaces.map((item) => item.slug),
      contains('general_chat'),
    );
    expect(
      kBelongSpaceSections
          .expand((section) => section.items)
          .map((item) => item.slug),
      contains('link_disciples_today'),
    );

    expect(
      collapsedComposerHint(bema: false, spaceSlug: 'general_chat'),
      'Share an unhurried thought in the General Chat space...',
    );
    expect(
      collapsedComposerHint(bema: true, spaceSlug: 'prayer'),
      'Share an unhurried thought in this group...',
    );
    expect(toneTagLabel('[Prayer Request]', bema: false), '[Prayer Request]');
    expect(toneTagLabel('[Prayer Request]', bema: true), 'Prayer Request');
    expect(toneFiltersForBrand(bema: false), kToneFilters);
    expect(
      toneFiltersForBrand(bema: true),
      isNot(contains('[Autism & Faith Meme]')),
    );
  });

  testWidgets('the default directory and room title stay Belong', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 2400);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: SensoryThemeData.getTheme(SensoryMode.sage),
          home: const Scaffold(
            body: BelongSpacesDirectoryView(
              selectedSpaceSlug: 'general_chat',
              onSelectSpaceItem: _ignoreSpace,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Prayer Sanctuary'), findsOneWidget);
    expect(find.text('Disciples Today'), findsOneWidget);
    expect(find.text('General Chat'), findsOneWidget);
  });

  testWidgets('the bema brand keeps three rooms and renames prayer', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 1600);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          communityBrandConfigProvider.overrideWithValue(
            const CommunityBrandConfig.bema(),
          ),
        ],
        child: MaterialApp(
          theme: SensoryThemeData.getTheme(SensoryMode.sage),
          home: Scaffold(
            body: Column(
              children: [
                SpaceNavigationBar(
                  selectedSpace: 'prayer',
                  onSelectSpace: (_) {},
                ),
                const Expanded(
                  child: BelongSpacesDirectoryView(
                    selectedSpaceSlug: 'prayer',
                    onSelectSpaceItem: _ignoreSpace,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('space_room_title')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('space_room_title'))).data,
      'Prayer',
    );
    expect(find.text('Disciples Today'), findsNothing);
    expect(find.text('General Chat'), findsNothing);
    expect(find.text('Weekly Study'), findsOneWidget);
    expect(find.text('Prayer Sanctuary'), findsNothing);
    expect(find.text('Online Resources / Videos'), findsOneWidget);
    expect(
      find.byKey(const Key('return_to_prayer_sanctuary_button')),
      findsNothing,
    );

    await tester.tap(find.byKey(const Key('space_switcher_popup_button')));
    await tester.pumpAndSettle();

    final menuItems = tester.widgetList<PopupMenuItem<String>>(
      find.byType(PopupMenuItem<String>),
    );
    expect(menuItems.map((item) => item.value).toList(), [
      'prayer',
      'study',
      'resources_videos',
    ]);
  });

  testWidgets('default tone filters keep Belong tags and brackets', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: ToneFilterRow(
              activeFilter: 'All',
              onSelectFilter: _ignoreFilter,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('[Autism & Faith Meme]'), findsOneWidget);
    expect(find.text('[Prayer Request]'), findsOneWidget);
  });

  testWidgets('bema tone filters hide Belong-only tags and drop brackets', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          communityBrandConfigProvider.overrideWithValue(
            const CommunityBrandConfig.bema(),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: ToneFilterRow(
              activeFilter: 'All',
              onSelectFilter: _ignoreFilter,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('[Autism & Faith Meme]'), findsNothing);
    expect(find.text('Autism & Faith Meme'), findsNothing);
    expect(find.text('[Prayer Request]'), findsNothing);
    expect(find.text('Prayer Request'), findsOneWidget);
  });
}

void _ignoreSpace(BelongSpaceItem item) {}

void _ignoreFilter(String value) {}
