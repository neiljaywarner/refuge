import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol_finders/patrol_finders.dart';
import 'package:refuge4serverpod/main.dart';
import 'package:refuge4serverpod/src/features/navigation/presentation/large_font_home_layout.dart';
import 'package:refuge4serverpod/src/features/profile/data/profile_storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// #1003: "Feed" was one space's posts, labeled as if it were every space.
/// A coming-soon page also said "Return to Feed" and opened the space list.
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ProfileStorageService.instance.clear();
  });

  tearDown(() async {
    ProfileStorageService.instance.clear();
  });

  patrolWidgetTest('the open space and the space list are different places', ($) async {
    $.tester.view.physicalSize = const Size(1200, 2400);
    $.tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      $.tester.view.resetPhysicalSize();
      $.tester.view.resetDevicePixelRatio();
    });
    await $.pumpWidgetAndSettle(RefugeApp(repository: LocalPostRepository()));

    expect($(const Key('subnav_feed_tab')), findsOneWidget);
    expect(find.text(thisSpaceSectionLabel('Prayer Sanctuary')), findsWidgets);
    expect(find.text(allSpacesSectionLabel), findsWidgets);
    expect(find.text('Feed'), findsNothing);

    expect($('David M. (UK)'), findsOneWidget);
    expect($('Pastor Thomas (Melbourne)'), findsNothing);
    expect($('Hannah W. (Dallas)'), findsNothing);

    final postsChip = $.tester.widget<ChoiceChip>(find.byKey(const Key('subnav_feed_tab')));
    final spacesChip = $.tester.widget<ChoiceChip>(find.byKey(const Key('subnav_spaces_tab')));
    expect(postsChip.selected, isTrue);
    expect(spacesChip.selected, isFalse);

    await $(const Key('subnav_spaces_tab')).tap();
    await $.pumpAndSettle();
    expect($(const Key('belong_spaces_directory_list')), findsOneWidget);
    expect($('David M. (UK)'), findsNothing);
    expect(
      $.tester.widget<ChoiceChip>(find.byKey(const Key('subnav_spaces_tab'))).selected,
      isTrue,
    );

    await $(const Key('space_tile_general_chat')).tap();
    await $.pumpAndSettle();

    expect($('Hannah W. (Dallas)'), findsOneWidget);
    expect($('David M. (UK)'), findsNothing);
    expect($('Pastor Thomas (Melbourne)'), findsNothing);
    expect(find.text(thisSpaceSectionLabel('General Chat')), findsWidgets);
    expect($.tester.widget<ChoiceChip>(find.byKey(const Key('subnav_feed_tab'))).selected, isTrue);
    expect($(const Key('belong_spaces_directory_list')), findsNothing);
  });
}
