import 'dart:convert';
import 'dart:io';

import 'fcm_delivery.dart';
import 'models.dart';
import 'push_policy.dart' as policy;
import 'store.dart';

const pushRegisterPath = '/api/push/register';
const pushDirectMessagePath = '/api/push/direct-message';

bool isPushApiPath(String path) => path == pushRegisterPath || path == pushDirectMessagePath;

class PushMessage {
  const PushMessage({
    required this.senderId,
    required this.senderName,
    required this.content,
    required this.recipientIds,
  });

  final String senderId;
  final String senderName;
  final String content;
  final List<String> recipientIds;
}

typedef PushResult = ({int status, Map<String, Object?> body});

/// Reads a stored direct message with the caller's Firebase ID token, so
/// Firestore rules still decide whether the caller may see it.
Future<PushMessage?> Function(String id, String idToken) firestorePushMessageReader([
  PushHttpTransport transport = sendPushHttp,
]) => (id, idToken) async {
  final response = await transport(
    PushHttpRequest(
      'GET',
      Uri.parse(
        'https://firestore.googleapis.com/v1/projects/belongonthespectrum'
        '/databases/(default)/documents/direct_messages/${Uri.encodeComponent(id)}',
      ),
      headers: {'authorization': 'Bearer $idToken'},
    ),
  );
  if (response.status == 401 || response.status == 403 || response.status == 404) {
    return null;
  }
  if (response.status != 200) {
    throw const HttpException('direct message lookup failed');
  }
  final doc = jsonDecode(response.body) as Map<String, Object?>;
  final fields = (doc['fields'] as Map<String, Object?>?) ?? const {};
  String text(Object? field) =>
      field is Map && field['stringValue'] is String ? field['stringValue']! as String : '';
  final recipients = <String>[];
  final recipientField = fields['recipientIds'];
  if (recipientField is Map) {
    final array = recipientField['arrayValue'];
    if (array is Map && array['values'] is List) {
      for (final value in array['values']! as List) {
        final recipient = text(value);
        if (recipient.isNotEmpty) recipients.add(recipient);
      }
    }
  }
  return PushMessage(
    senderId: text(fields['senderId']),
    senderName: text(fields['senderName']),
    content: text(fields['content']),
    recipientIds: recipients,
  );
};

/// Authenticated push registration and delivery. The caller passes a uid that
/// has already been verified; no request field can choose that uid.
class PushApi {
  PushApi({
    required this.store,
    required this.readMessage,
    required this.claimDelivery,
    required this.releaseDelivery,
    required this.sender,
  });

  final BelongStore store;
  final Future<PushMessage?> Function(String id, String idToken) readMessage;
  final Future<bool> Function(String messageId, String recipientId) claimDelivery;
  final Future<void> Function(String messageId, String recipientId) releaseDelivery;
  final Future<bool> Function(Map<String, Object?> payload)? sender;

  static const _schedules = {'twiceDaily', 'morningOnly', 'immediateGentle', 'muted'};

  Future<PushResult> handle({
    required String method,
    required String path,
    required String uid,
    required String idToken,
    required Object? body,
  }) async {
    if (method.toUpperCase() != 'POST') {
      return (status: 405, body: {'error': 'method not allowed'});
    }
    try {
      if (body is! Map) throw const FormatException('JSON object is required');
      final json = <String, Object?>{
        for (final entry in body.entries) entry.key.toString(): entry.value,
      };
      if (path == pushRegisterPath) return await _register(uid, json);
      if (path == pushDirectMessagePath) return await _send(uid, idToken, json);
      return (status: 404, body: {'error': 'unknown route'});
    } on _InvalidPushRequest catch (error) {
      return (status: 400, body: {'error': error.message});
    } on FormatException {
      return (status: 400, body: {'error': 'JSON object is required'});
    } catch (_) {
      return (status: 503, body: {'error': 'push service is unavailable'});
    }
  }

  Future<PushResult> _register(String uid, Map<String, Object?> json) async {
    const allowed = {'enabled', 'schedule', 'fcmToken'};
    if (json.keys.any((key) => !allowed.contains(key))) {
      throw const _InvalidPushRequest('unexpected registration field');
    }
    final enabled = json['enabled'];
    final schedule = json['schedule'];
    final raw = json['fcmToken'];
    if (enabled is! bool) throw const _InvalidPushRequest('enabled must be a boolean');
    if (schedule is! String || !_schedules.contains(schedule)) {
      throw const _InvalidPushRequest('schedule is not valid');
    }
    if (raw != null && (raw is! String || raw.length > 4096)) {
      throw const _InvalidPushRequest('fcmToken is not valid');
    }
    final active = enabled && schedule != 'muted';
    final token = raw is String ? raw.trim() : '';
    final registered = policy.shouldSendDirectMessagePush(
      enabled: active,
      schedule: schedule,
      fcmToken: token,
    );
    await store.upsertDevice(
      PushDevice(
        memberId: uid,
        enabled: active,
        schedule: schedule,
        fcmToken: registered ? token : '',
      ),
    );
    return (status: 200, body: {'ok': true, 'registered': registered});
  }

  Future<PushResult> _send(String uid, String idToken, Map<String, Object?> json) async {
    if (json.length != 1 || !json.containsKey('messageId')) {
      throw const _InvalidPushRequest('only messageId is accepted');
    }
    final id = json['messageId'];
    if (id is! String || !RegExp(r'^[A-Za-z0-9][A-Za-z0-9._@-]{0,127}$').hasMatch(id)) {
      throw const _InvalidPushRequest('messageId is not valid');
    }
    final message = await readMessage(id, idToken);
    if (message == null) {
      return (status: 200, body: {'sent': 0, 'reason': 'message not readable'});
    }
    if (message.senderId != uid) {
      return (status: 403, body: {'error': 'not the sender'});
    }
    final deliver = sender;
    if (deliver == null) {
      return (status: 200, body: {'sent': 0, 'reason': 'push credential is not configured'});
    }

    final body = policy.directMessagePushBody(message.senderName, message.content);
    var sent = 0;
    var skipped = 0;
    var failed = 0;
    for (final recipient in message.recipientIds.toSet()) {
      if (recipient.isEmpty || recipient == uid) {
        skipped += 1;
        continue;
      }
      final device = await store.readDevice(recipient);
      if (device == null ||
          !policy.shouldSendDirectMessagePush(
            enabled: device.enabled,
            schedule: device.schedule,
            fcmToken: device.fcmToken,
          )) {
        skipped += 1;
        continue;
      }
      if (!await claimDelivery(id, recipient)) {
        skipped += 1;
        continue;
      }
      final quiet = policy.directMessageIsQuiet(device.schedule);
      var ok = false;
      try {
        ok = await deliver({
          'message': {
            'token': device.fcmToken.trim(),
            'notification': {'title': 'Belong', 'body': body},
            'data': {
              'type': 'direct_message',
              'category': 'direct_message',
              'title': 'Belong',
              'body': body,
              'quiet': quiet ? 'true' : 'false',
            },
            'android': policy.directMessageAndroidConfig(device.schedule),
          },
        });
      } catch (_) {
        ok = false;
      }
      if (ok) {
        sent += 1;
      } else {
        failed += 1;
        await releaseDelivery(id, recipient);
      }
    }
    return (
      status: 200,
      body: {'sent': sent, 'skipped': skipped, 'failed': failed, 'reason': null},
    );
  }
}

class _InvalidPushRequest implements Exception {
  const _InvalidPushRequest(this.message);
  final String message;
}
