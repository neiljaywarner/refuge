import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:patrol_finders/patrol_finders.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/core/config/other_site_info_button.dart';
import 'package:refuge4serverpod/src/core/presentation/flavor_environment_chip.dart';
import 'package:refuge4serverpod/src/features/about/presentation/about_build_stamp.dart';
import 'package:refuge4serverpod/src/features/auth/presentation/auth_help_and_about_sheet.dart';
import 'package:refuge4serverpod/src/features/auth/presentation/refuge_auth_sheet.dart';

void main() {
  group('Milestone 1.0 RC / v0.9.9 Auth Help & About Verification (#855)', () {
    Widget buildSheet({AppFlavor flavor = AppFlavor.dev}) => ProviderScope(
      child: MaterialApp(home: Scaffold(body: RefugeAuthSheet())),
    );

    Widget buildHelpButton({
      AppFlavor flavor = AppFlavor.dev,
      Future<AppVersionLabel> Function()? loadVersion,
      bool debugMode = true,
    }) => ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: Center(
            child: AuthHelpAndAboutButton(
              flavor: flavor,
              loadVersion: loadVersion,
              debugMode: debugMode,
            ),
          ),
        ),
      ),
    );

    patrolWidgetTest('RefugeAuthSheet renders Help & About button', ($) async {
      await $.pumpWidgetAndSettle(buildSheet());

      expect($(const Key('auth_help_and_about_button')), findsOneWidget);
    });

    patrolWidgetTest('Tapping Help & About button displays version badge and dev env link', (
      $,
    ) async {
      Future<AppVersionLabel> mockVersion() async =>
          const AppVersionLabel(version: '0.9.9', buildNumber: '9990');

      await $.pumpWidgetAndSettle(buildHelpButton(flavor: AppFlavor.dev, loadVersion: mockVersion));

      await $(const Key('auth_help_and_about_button')).tap();
      await $.pumpAndSettle();

      // Verify title & version label
      expect($('Help & About Belong'), findsOneWidget);
      expect($('Development / Pre-Prod Environment'), findsNothing);
      expect($('Belong on the Spectrum'), findsWidgets);
      expect($(const Key('auth_help_version_label')), findsOneWidget);
      expect($('Belong on the Spectrum (v0.9.9+9990)'), findsOneWidget);

      // Debug builds keep a switcher, without another deployment's domain.
      expect($(const Key('auth_help_switch_env_button')), findsOneWidget);
      expect($('Open public community'), findsOneWidget);
      expect($('Open Public Community (belongonthespectrum.web.app)'), findsNothing);
      expect(find.textContaining('belongonthespectrum.web.app'), findsNothing);
      expect(find.textContaining('dev-belongonthespectrum.web.app'), findsNothing);

      // Dismiss dialog
      await $(const Key('auth_help_dialog_dismiss_button')).tap();
      await $.pumpAndSettle();
      expect($('Help & About Belong'), findsNothing);
    });

    patrolWidgetTest('Prod flavor renders Production badge and dev link', ($) async {
      Future<AppVersionLabel> mockVersion() async =>
          const AppVersionLabel(version: '0.9.9', buildNumber: '9990');

      await $.pumpWidgetAndSettle(
        buildHelpButton(flavor: AppFlavor.prod, loadVersion: mockVersion),
      );

      await $(const Key('auth_help_and_about_button')).tap();
      await $.pumpAndSettle();

      expect($('Belong on the Spectrum'), findsWidgets);
      expect($('Production Environment'), findsNothing);
      expect($(const Key('auth_help_switch_env_button')), findsOneWidget);
      expect($('Open development site'), findsOneWidget);
      expect($('Open Development Site (dev-belongonthespectrum.web.app)'), findsNothing);
      expect(find.textContaining('dev-belongonthespectrum.web.app'), findsNothing);
    });

    patrolWidgetTest('user-facing help hides pre-prod copy, domains, DEV badge, and site URLs', (
      $,
    ) async {
      Future<AppVersionLabel> mockVersion() async =>
          const AppVersionLabel(version: '0.9.9', buildNumber: '9990');

      await $.pumpWidgetAndSettle(
        buildHelpButton(flavor: AppFlavor.dev, loadVersion: mockVersion, debugMode: false),
      );
      await $(const Key('auth_help_and_about_button')).tap();
      await $.pumpAndSettle();

      expect($('Development / Pre-Prod Environment'), findsNothing);
      expect($('development preview'), findsNothing);
      expect($(const Key('auth_help_switch_env_button')), findsNothing);
      expect(find.textContaining('belongonthespectrum.web.app'), findsNothing);
      expect(find.textContaining('pre-prod'), findsNothing);
      expect(find.textContaining('Pre-Prod'), findsNothing);

      await $.pumpWidgetAndSettle(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                FlavorEnvironmentChip(tag: 'DEV', debugMode: false),
                OtherSiteInfoButton(flavor: AppFlavor.dev, debugMode: false),
              ],
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('flavor_environment_chip_DEV')), findsNothing);
      expect(find.text('DEV'), findsNothing);
      expect(find.byKey(const Key('other_site_info_button')), findsNothing);
      expect(find.textContaining('belongonthespectrum.web.app'), findsNothing);
    });
  });
}
