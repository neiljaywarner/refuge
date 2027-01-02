import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/features/reflections/presentation/community_anchor_banner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/text_scale.dart';
import 'large_text_surfaces.dart';

void main() {
  testWidgets('home feed and bottom nav stay usable at large text scales', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      for (final scale in largeTextScales) {
        final session = await pumpHomeAtScale(tester, scale);
        expect(find.text('Belong'), findsWidgets);
        expect(find.text('Refuge'), findsWidgets);
        expect(find.byKey(const Key('bottom_nav_tab_home')), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('Home tab')), findsOneWidget);

        if (scale > 1.3) {
          // Vote & Feedback lives in the home menu once text is this large.
          await tester.tap(find.byKey(const Key('large_font_open_drawer_button')));
          await settleLargeText(tester);
          await tester.ensureVisible(find.byKey(const Key('open_feedback_and_voting_button')));
          await tester.pump();
          // The drawer covers the app bar's semantics. Close it before the
          // Sign In checks below read that bar.
          tester.state<ScaffoldState>(find.byType(Scaffold)).closeDrawer();
          await settleLargeText(tester);
        } else {
          final feedScroll = find.descendant(
            of: find.byKey(const Key('home_feed_scroll')),
            matching: find.byWidgetPredicate(
              (widget) => widget is Scrollable && widget.axisDirection == AxisDirection.down,
            ),
          );
          await tester.scrollUntilVisible(
            find.byKey(const Key('open_feedback_and_voting_button')),
            240,
            scrollable: feedScroll.first,
          );
        }
        await tester.pump();
        session.check();
        expectMinTapTarget(tester, find.byKey(const Key('bottom_nav_tab_home')));
        expectMinTapTarget(tester, find.byKey(const Key('home_top_bar_sign_in_button')));
        final signIn = find.byKey(const Key('home_top_bar_sign_in_button'));
        if (scale >= 2) {
          expect(find.descendant(of: signIn, matching: find.text('Sign In')), findsNothing);
          expect(find.byTooltip('Sign In'), findsOneWidget);
          expect(find.bySemanticsLabel('Sign In'), findsWidgets);
        } else {
          expect(find.descendant(of: signIn, matching: find.text('Sign In')), findsOneWidget);
        }
        if (scale == 1) {
          // Vote & Feedback now lives in the feed scroll, so bringing it on
          // screen moves the welcome card up. Measure the card from the top.
          final feedScroll = find.descendant(
            of: find.byKey(const Key('home_feed_scroll')),
            matching: find.byWidgetPredicate(
              (widget) => widget is Scrollable && widget.axisDirection == AxisDirection.down,
            ),
          );
          tester.state<ScrollableState>(feedScroll.first).position.jumpTo(0);
          await tester.pump();
          final banner = tester.getSize(find.byKey(const Key('organizer_message_banner')));
          final message = tester.getSize(find.textContaining('peaceful sanctuary'));
          expect(message.width, greaterThan(banner.width * 0.55));
        }
      }
    } finally {
      handle.dispose();
    }
  });

  testWidgets('welcome banner does not show another deployment domain', (tester) async {
    final session = await pumpWithTextScale(
      tester,
      const CommunityAnchorBanner(primaryColor: Color(0xFF2E6B56), isContrast: false),
      scale: 1,
      surface: const Size(560, 800),
      shell: (child) => ProviderScope(child: child),
    );

    expect(find.text('Welcome to Belong on the Spectrum'), findsOneWidget);
    expect(find.textContaining('belongonthespectrum.web.app'), findsNothing);
    expect(find.textContaining('dev-belongonthespectrum.web.app'), findsNothing);
    expect(find.textContaining('refugesite.com'), findsNothing);
    session.check();
  });

  testWidgets('saved-post notice dismisses instead of staying on screen', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final session = await pumpHomeAtScale(tester, 1, surface: const Size(1200, 2400));
    final bookmark = find.byKey(const Key('save_post_button_1'));
    expect(bookmark, findsOneWidget);
    await tester.ensureVisible(bookmark);
    await tester.tap(bookmark);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('🔖 Saved to your private Saved for Later space.'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('🔖 Saved to your private Saved for Later space.'), findsNothing);
    session.check();
  });
}
