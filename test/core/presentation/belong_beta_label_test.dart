// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge4serverpod/src/core/config/app_flavor.dart';
import 'package:refuge4serverpod/src/core/config/belong_qa_powersync_config.dart';
import 'package:refuge4serverpod/src/core/presentation/flavor_environment_chip.dart';
import 'package:refuge4serverpod/src/features/auth/presentation/simple_sign_in_screen.dart';

void main() {
  testWidgets('QA flavor shows the belong-beta label', (tester) async {
    expect(AppFlavor.qa.environmentTag, AppFlavor.belongBetaLabel);
    expect(AppFlavor.qa.launcherTitle, contains(AppFlavor.belongBetaLabel));
    expect(AppFlavor.qa.powerSyncEndpoint, BelongQaPowerSyncConfig.endpoint);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              FlavorEnvironmentChip(tag: AppFlavor.qa.environmentTag!),
              Builder(
                builder: (context) =>
                    signInWallTitleText(context, signInWallTitle(AppFlavor.qa)),
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('belong-beta'), findsOneWidget);
    expect(find.textContaining('belong-beta'), findsNWidgets(2));
  });
}
