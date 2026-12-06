import 'package:flutter/foundation.dart';
import 'package:marionette_flutter/marionette_flutter.dart';

import 'main.dart';
import 'src/core/config/belong_qa_powersync_config.dart';

/// QA flavor (`flutter run -t lib/main_qa.dart`).
///
/// The chrome says [AppFlavor.belongBetaLabel]. [BelongQaPowerSyncConfig]
/// names the endpoint. This entrypoint does not open a sync connection.
void main() async {
  const flavor = AppFlavor.qa;
  if (flavor.powerSyncEndpoint != BelongQaPowerSyncConfig.endpoint) {
    throw StateError('QA flavor is not pointed at BelongQaPowerSyncConfig');
  }
  if (!kReleaseMode) {
    MarionetteBinding.ensureInitialized();
  }
  await bootstrapBelongApp(flavor: flavor);
}
