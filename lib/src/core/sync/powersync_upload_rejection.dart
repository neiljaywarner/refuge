import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:powersync/powersync.dart';

import '../../features/auth/domain/preprod_demo_account.dart';
import 'gateway_powersync_connector.dart';

/// A post or comment the gateway refused with a conclusive 4xx.
class const PowerSyncRejectedWrite({
  required final String table,
  required final String id,
  required final String content,
  final String? postId,
});

/// Process-wide notice that a queued post or comment was refused.
///
/// The connector completes the CRUD transaction on a conclusive reject, so the
/// upload is not retried. Listeners remove the local row and tell the member.
class PowerSyncUploadRejectionBus extends ChangeNotifier {
  final _events = StreamController<PowerSyncRejectedWrite>.broadcast();
  PowerSyncRejectedWrite? _latest;

  Stream<PowerSyncRejectedWrite> get events => _events.stream;

  PowerSyncRejectedWrite? get latest => _latest;

  void publish(PowerSyncRejectedWrite write) {
    _latest = write;
    if (!_events.isClosed) _events.add(write);
    notifyListeners();
  }
}

final powerSyncUploadRejectionBus = PowerSyncUploadRejectionBus();

/// Surfaces a refused post or comment. Demo writes stay local and stay quiet.
///
/// A conclusive reject already completed the queue entry, so this does not
/// upload again. The local row is removed so the feed does not keep a post the
/// server never accepted.
Future<void> handlePowerSyncUploadRejected(
  PowerSyncDatabase database,
  GatewayUploadFailure failure, {
  bool? demoSession,
  PowerSyncUploadRejectionBus? bus,
}) async {
  final demo = demoSession ?? preProdDemoSessionStore.isActive;
  if (demo) return;
  final sink = bus ?? powerSyncUploadRejectionBus;
  for (final entry in failure.entries) {
    final op = entry.op.toUpperCase();
    if (op != 'PUT' && op != 'PATCH') continue;
    if (entry.table == 'belong_posts') {
      final content = await _contentOf(database, 'belong_posts', entry.id);
      await database.execute('DELETE FROM belong_posts WHERE id = ?', [entry.id]);
      sink.publish(PowerSyncRejectedWrite(table: entry.table, id: entry.id, content: content));
    } else if (entry.table == 'belong_comments') {
      final row = await database.getOptional(
        'SELECT data, post_id FROM belong_comments WHERE id = ?',
        [entry.id],
      );
      final content = _contentFromData(row?['data']);
      final postId = row?['post_id'] as String?;
      await database.execute('DELETE FROM belong_comments WHERE id = ?', [entry.id]);
      sink.publish(
        PowerSyncRejectedWrite(table: entry.table, id: entry.id, content: content, postId: postId),
      );
    }
  }
}

Future<String> _contentOf(PowerSyncDatabase database, String table, String id) async {
  final row = await database.getOptional('SELECT data FROM $table WHERE id = ?', [id]);
  return _contentFromData(row?['data']);
}

String _contentFromData(Object? raw) {
  if (raw is! String || raw.isEmpty) return '';
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map && decoded['content'] is String) {
      return (decoded['content'] as String).trim();
    }
  } on Object {
    return '';
  }
  return '';
}
