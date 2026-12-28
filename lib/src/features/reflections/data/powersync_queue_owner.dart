import 'package:powersync/powersync.dart';

/// Raised when a PowerSync copy of a member's posts or comments could not be
/// confirmed erased. Circle Ban records the step as pending instead of done.
class const PowerSyncEraseUnconfirmedException(final String store) implements Exception {
  @override
  String toString() =>
      'PowerSyncEraseUnconfirmedException: $store erase is not confirmed in PowerSync';
}

/// Runs [sql] only while the shared upload queue still belongs to [uid].
///
/// The check and the insert share one write transaction, so an account switch
/// that claims the queue after the legacy write started cannot receive the
/// earlier member's row. A database without a `sync_owner` row is unclaimed.
Future<bool> enqueueIfQueueOwnedBy(
  PowerSyncDatabase database,
  String uid,
  String sql,
  List<Object?> parameters,
) => database.writeTransaction((tx) async {
  String? owner;
  try {
    owner = (await tx.getOptional('SELECT uid FROM sync_owner'))?['uid'] as String?;
  } catch (_) {
    owner = null;
  }
  if (owner != null && owner != uid) return false;
  await tx.execute(sql, parameters);
  return true;
});
