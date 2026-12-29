import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../../core/config/app_flavor.dart';
import '../../../core/sync/feature_votes_powersync_bootstrap.dart';
import '../../branding/domain/community_brand_config.dart';
import '../domain/calm_notification_preferences.dart';
import '../domain/direct_message_push_policy.dart';

/// A delivered Firestore message is the only one that may ask for a card.
bool shouldRequestDirectMessagePush(String outcomeName) => outcomeName == 'delivered';

String? _gateway;

/// Uses the same gateway origin as PowerSync. Disabled until startup, and always
/// disabled for production.
void configureDirectMessagePush(AppFlavor flavor) {
  _gateway = flavor.isProduction
      ? null
      : resolveFeatureVotesSyncEndpointConfig(flavor: flavor)?.gatewayBaseUrl;
}

/// Sends authenticated registration and delivery requests to the gateway.
class DirectMessagePushClient {
  DirectMessagePushClient({
    required this.gateway,
    required this.getIdToken,
    required this.client,
    this.bema = false,
  });

  final String gateway;
  final Future<String?> Function() getIdToken;
  final http.Client client;
  final bool bema;

  Future<void> register(CalmNotificationPreferences prefs) {
    final acceptable = shouldSendDirectMessagePush(
      enabled: prefs.enabled,
      schedule: prefs.schedule.name,
      fcmToken: prefs.fcmToken,
    );
    final enabled = prefs.enabled && prefs.schedule != CalmDigestSchedule.muted;
    if (!shouldExecuteDirectMessagePushCall(bema: bema, action: 'register', enabled: enabled)) {
      return Future.value();
    }
    return _post('/api/push/register', {
      'enabled': enabled,
      'schedule': prefs.schedule.name,
      'fcmToken': acceptable ? prefs.fcmToken : '',
    });
  }

  Future<void> send(String messageId) {
    if (messageId.trim().isEmpty ||
        !shouldExecuteDirectMessagePushCall(bema: bema, action: 'send', enabled: true)) {
      return Future.value();
    }
    return _post('/api/push/direct-message', {'messageId': messageId});
  }

  Future<void> _post(String path, Map<String, Object?> body) async {
    try {
      final token = await getIdToken();
      if (token == null || token.isEmpty) return;
      final response = await client
          .post(
            Uri.parse(gateway).resolve(path),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        debugPrint('dm-push http ${response.statusCode}');
      }
    } catch (error) {
      // The message remains in Firestore and the preference remains stored.
      debugPrint('dm-push request failed: ${error.runtimeType}');
    }
  }
}

/// Registers this phone with the gateway for the signed-in member.
Future<void> registerDirectMessagePush(CalmNotificationPreferences prefs) =>
    _withClient((client) => client.register(prefs));

/// Asks the gateway to notify recipients of a message that Firestore accepted.
Future<void> requestDirectMessagePush(String messageId) async {
  if (messageId.trim().isEmpty) return;
  await _withClient((client) => client.send(messageId));
}

Future<void> _withClient(Future<void> Function(DirectMessagePushClient) action) async {
  final gateway = _gateway;
  if (gateway == null) return;
  http.Client? client;
  try {
    if (Firebase.apps.isEmpty) return;
    final auth = FirebaseAuth.instance;
    final user = auth.currentUser;
    if (user == null) return;
    client = http.Client();
    await action(
      DirectMessagePushClient(
        gateway: gateway,
        client: client,
        bema: kIsBemaBrand,
        getIdToken: () async {
          final token = await user.getIdToken();
          return auth.currentUser?.uid == user.uid ? token : null;
        },
      ),
    );
  } catch (error) {
    debugPrint('dm-push request failed: ${error.runtimeType}');
  } finally {
    client?.close();
  }
}
