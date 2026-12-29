/// Server copy of lib/src/features/notifications/domain/direct_message_push_policy.dart.
/// The server Docker context cannot include the Flutter app. A parity test
/// checks this copy against the app policy and the previous function.
bool shouldSendDirectMessagePush({
  required bool enabled,
  required String schedule,
  required String? fcmToken,
}) {
  if (!enabled || schedule == 'muted') return false;
  final token = fcmToken?.trim() ?? '';
  if (token.isEmpty || token.startsWith('fcm_token_calm')) return false;
  return true;
}

bool directMessageIsQuiet(String schedule) => schedule == 'immediateGentle';

String directMessagePushBody(String senderName, String content) {
  final name = senderName.trim().isEmpty ? 'Fellow Member' : senderName.trim();
  final snippet = content.trim();
  if (snippet.isEmpty) return '$name sent you a direct message';
  final short = snippet.length <= 80 ? snippet : snippet.substring(0, 80);
  return '$name sent you a direct message: "$short"';
}

Map<String, Object?> directMessageAndroidConfig(String schedule) => directMessageIsQuiet(schedule)
    ? {
        'priority': 'NORMAL',
        'notification': {
          'channel_id': 'calm_digest_channel_v2',
          'default_sound': false,
          'default_vibrate_timings': false,
        },
      }
    : {
        'priority': 'HIGH',
        'notification': {'channel_id': 'direct_messages'},
      };
