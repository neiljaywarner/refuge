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
  final String? authorId,
  final String? spaceKey,
});

/// Process-wide notice that a queued post or comment was refused.
///
/// Pending writes stay until a composer for that account consumes them, so a
/// rejection that arrives with no composer mounted is not lost.
class PowerSyncUploadRejectionBus extends ChangeNotifier {
  final _events = StreamController<PowerSyncRejectedWrite>.broadcast();
  final _pending = <PowerSyncRejectedWrite>[];

  Stream<PowerSyncRejectedWrite> get events => _events.stream;

  List<PowerSyncRejectedWrite> get pending => List.unmodifiable(_pending);

  void publish(PowerSyncRejectedWrite write) {
    _pending.removeWhere((existing) => existing.id == write.id && existing.table == write.table);
    _pending.add(write);
    if (!_events.isClosed) _events.add(write);
    notifyListeners();
  }

  /// Drops a rejection after the matching composer has restored the draft.
  void consume(PowerSyncRejectedWrite write) {
    _pending.removeWhere((existing) => existing.id == write.id && existing.table == write.table);
  }

  /// Clears refusals that belong to a previous account.
  void retainAccount(String? accountId) {
    final uid = accountId?.trim() ?? '';
    _pending.removeWhere((write) {
      final owner = write.authorId?.trim() ?? '';
      return owner.isNotEmpty && owner != uid;
    });
  }
}

final powerSyncUploadRejectionBus = PowerSyncUploadRejectionBus();

/// Surfaces a refused post or comment. Demo writes stay local and stay quiet.
///
/// Content comes from the refused CRUD payload first, so a row removed by
/// reconciliation cannot blank the restored draft.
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
      final row = await _readRow(
        database,
        'SELECT data, author_id, space_key FROM belong_posts WHERE id = ?',
        entry.id,
      );
      final content = entry.content.isNotEmpty ? entry.content : _contentFromData(row?['data']);
      sink.publish(
        PowerSyncRejectedWrite(
          table: entry.table,
          id: entry.id,
          content: content,
          authorId: entry.authorId ?? row?['author_id'] as String?,
          spaceKey: entry.spaceKey ?? row?['space_key'] as String?,
        ),
      );
      // A refused insert never reached the server. A refused update must keep
      // the row that was already synced.
      if (op == 'PUT') {
        await _deleteRow(database, 'DELETE FROM belong_posts WHERE id = ?', entry.id);
      }
    } else if (entry.table == 'belong_comments') {
      final row = await _readRow(
        database,
        'SELECT data, post_id, author_id FROM belong_comments WHERE id = ?',
        entry.id,
      );
      final content = entry.content.isNotEmpty ? entry.content : _contentFromData(row?['data']);
      sink.publish(
        PowerSyncRejectedWrite(
          table: entry.table,
          id: entry.id,
          content: content,
          postId: entry.postId ?? row?['post_id'] as String?,
          authorId: entry.authorId ?? row?['author_id'] as String?,
        ),
      );
      if (op == 'PUT') {
        await _deleteRow(database, 'DELETE FROM belong_comments WHERE id = ?', entry.id);
      }
    }
  }
}

Future<Map<String, Object?>?> _readRow(PowerSyncDatabase database, String sql, String id) async {
  for (var attempt = 0; attempt < 2; attempt++) {
    try {
      return await database.getOptional(sql, [id]);
    } on Object {
      if (attempt == 1) return null;
    }
  }
  return null;
}

Future<void> _deleteRow(PowerSyncDatabase database, String sql, String id) async {
  for (var attempt = 0; attempt < 2; attempt++) {
    try {
      await database.execute(sql, [id]);
      return;
    } on Object {
      if (attempt == 1) return;
    }
  }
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
