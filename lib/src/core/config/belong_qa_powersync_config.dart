/// QA PowerSync endpoint. Configuration only.
///
/// The intended server storage is `storage: type: postgresql`. This file does
/// not import a sync client and does not open a connection.
class BelongQaPowerSyncConfig {
  const BelongQaPowerSyncConfig._();

  static const String host = 'belong-qa.refugesite.com';

  /// Override with `--dart-define=BELONG_QA_POWERSYNC_URL=`.
  static const String endpoint = String.fromEnvironment(
    'BELONG_QA_POWERSYNC_URL',
    defaultValue: 'https://belong-qa.refugesite.com/powersync',
  );
}
