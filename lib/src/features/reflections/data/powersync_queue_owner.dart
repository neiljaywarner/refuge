import 'package:powersync/powersync.dart';

/// Raised when a PowerSync copy of a member's posts or comments could not be
/// confirmed erased on the server. Circle Ban keeps the step pending until a
/// server-side erase endpoint confirms deletion.
class const PowerSyncEraseUnconfirmedException(final String store) implements Exception {
  @override
  String toString() =>
      'PowerSyncEraseUnconfirmedException: $store erase requires server-side confirmation in PowerSync';
}

/// Runs [sql] only while the shared upload queue still belongs to [uid].
///
/// The check and the write share one transaction, so an account switch that
/// claims the queue after the legacy write started cannot receive the earlier
/// member's row. When the database has a `sync_owner` table with no owner yet,
/// this transaction claims ownership for [uid] so a different member's first
/// `_claimQueue` clears this queued operation instead of inheriting it.
Future<bool> enqueueIfQueueOwnedBy(
  PowerSyncDatabase database,
  String uid,
  String sql,
  List<Object?> parameters,
) => database.writeTransaction((tx) async {
  String? owner;
  var hasSyncOwnerTable = true;
  try {
    owner = (await tx.getOptional('SELECT uid FROM sync_owner'))?['uid'] as String?;
  } catch (_) {
    hasSyncOwnerTable = false;
    owner = null;
  }
  if (owner != null && owner != uid) return false;
  if (hasSyncOwnerTable && owner == null) {
    await tx.execute('DELETE FROM sync_owner');
    await tx.execute('INSERT INTO sync_owner (id, uid) VALUES (?, ?)', ['owner', uid]);
  }
  await tx.execute(sql, parameters);
  return true;
});
