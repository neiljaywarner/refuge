import '../domain/calm_notification_preferences.dart';

/// A delivered Firestore message is the only one that may ask for a card.
bool shouldRequestDirectMessagePush(String outcomeName) => outcomeName == 'delivered';

/// Direct-message push used to register this phone with a hosted function.
///
/// Belong no longer calls that function. The in-app bell and the Firestore
/// message are unchanged. Kept so preference saves keep the same call shape.
Future<void> registerDirectMessagePush(CalmNotificationPreferences prefs) async {}

/// Direct-message push cards are no longer requested from a hosted function.
Future<void> requestDirectMessagePush(String messageId) async {}
