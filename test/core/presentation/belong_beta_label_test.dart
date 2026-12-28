// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/core/config/belong_qa_powersync_config.dart';
import 'package:refuge4serverpod/src/features/auth/presentation/simple_sign_in_screen.dart';

void main() {
  testWidgets('QA flavor shows the belong-beta label', (tester) async {
    expect(AppFlavor.qa.environmentTag, AppFlavor.belongBetaLabel);
    expect(AppFlavor.qa.launcherTitle, contains(AppFlavor.belongBetaLabel));
    expect(AppFlavor.qa.powerSyncEndpoint, BelongQaPowerSyncConfig.endpoint);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => signInWallTitleText(
              context,
              signInWallTitle(),
              environmentTag: AppFlavor.qa.environmentTag,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Sign in to Belong on the Spectrum'), findsOneWidget);
    expect(find.byKey(const Key('flavor_environment_chip_belong-beta')), findsOneWidget);
    expect(find.text('belong-beta'), findsOneWidget);
  });
}
