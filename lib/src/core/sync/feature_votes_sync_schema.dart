import 'package:powersync/powersync.dart';

import 'secure_origin.dart';

/// Local `feature_votes` table mirrored from the preprod Postgres schema.
///
/// PowerSync stores the row key in `id`. `voter_ids` is a JSON array string,
/// matching the preprod `voter_ids TEXT` column.
const featureVotesSyncSchema = Schema([
  Table('feature_votes', [
    Column.integer('votes'),
    Column.text('voter_ids'),
    Column.text('updated_at'),
  ]),
]);

/// Device-only record of the member whose votes this database may queue.
const syncOwnerTable = Table.localOnly('sync_owner', [Column.text('uid')]);

/// Gateway and sync origins used by the Feature Votes connector.
class const RefugeSyncEndpointConfig({
  required final String gatewayBaseUrl,
  required final String powerSyncUrl,
}) {
  /// Reads `GATEWAY_BASE_URL` and `POWERSYNC_URL`, or `null` when either is absent.
  ///
  /// Remote origins must use HTTPS. Loopback HTTP is allowed for local QA.
  static RefugeSyncEndpointConfig? fromEnvironment() {
    const gateway = String.fromEnvironment('GATEWAY_BASE_URL');
    const powerSync = String.fromEnvironment('POWERSYNC_URL');
    if (gateway.isEmpty || powerSync.isEmpty) return null;
    if (!isSecureSyncOrigin(gateway) || !isSecureSyncOrigin(powerSync)) return null;
    return .new(gatewayBaseUrl: gateway, powerSyncUrl: powerSync);
  }
}
