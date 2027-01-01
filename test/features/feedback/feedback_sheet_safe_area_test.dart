// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import './../step/a_member_opens_vote_on_features_with_bottom_padding_view_padding_and_keyboard.dart';
import './../step/the_vote_on_features_sheet_is_visible.dart';
import './../step/the_sheet_sits_above_the_pixel_navigation_bar.dart';
import './../step/the_list_inside_the_sheet_keeps_its_own_spacing.dart';
import './../step/the_sheet_adds_the_navigation_bar_only_once.dart';
import './../step/the_sheet_uses_the_pixel_keyboard_space.dart';
import './../step/the_home_screen_is_shown_with_a_pixel_system_navigation_bar.dart';
import './../step/home_and_the_bottom_bar_are_visible.dart';
import './../step/the_page_body_does_not_add_a_second_gap.dart';
import './../step/the_bottom_bar_clears_the_system_bar_once.dart';

void main() {
  group('''Feedback sheet clears the Android navigation bar''', () {
    testWidgets('''The feedback sheet clears the navigation bar''', (tester) async {
      await aMemberOpensVoteOnFeaturesWithBottomPaddingViewPaddingAndKeyboard(tester, 0, 48, 0);
      await theVoteOnFeaturesSheetIsVisible(tester);
      await theSheetSitsAboveThePixelNavigationBar(tester, 48);
      await theListInsideTheSheetKeepsItsOwnSpacing(tester);
    });
    testWidgets('''The feedback sheet is not padded twice''', (tester) async {
      await aMemberOpensVoteOnFeaturesWithBottomPaddingViewPaddingAndKeyboard(tester, 48, 48, 0);
      await theVoteOnFeaturesSheetIsVisible(tester);
      await theSheetAddsTheNavigationBarOnlyOnce(tester);
      await theListInsideTheSheetKeepsItsOwnSpacing(tester);
    });
    testWidgets('''The keyboard replaces the navigation bar on the sheet''', (tester) async {
      await aMemberOpensVoteOnFeaturesWithBottomPaddingViewPaddingAndKeyboard(tester, 0, 48, 300);
      await theVoteOnFeaturesSheetIsVisible(tester);
      await theSheetUsesThePixelKeyboardSpace(tester, 300);
    });
    testWidgets('''The home bottom bar is not padded twice''', (tester) async {
      await theHomeScreenIsShownWithAPixelSystemNavigationBar(tester, 48);
      await homeAndTheBottomBarAreVisible(tester);
      await thePageBodyDoesNotAddASecondGap(tester);
      await theBottomBarClearsTheSystemBarOnce(tester);
    });
  });
}
