import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

/// Asks for a stored note to be filed as a GitHub issue.
///
/// Returns null when no issue was filed. The Firestore note stays either way.
typedef MemberFeedbackForward = Future<({int number, String htmlUrl})?> Function(String feedbackId);

/// Production caller. Tests pass a [MemberFeedbackForward] instead.
///
/// Belong no longer forwards feedback through a hosted function, so this
/// returns null. Feedback notes are persisted in Cloud Firestore
/// `member_feedback`.
Future<({int number, String htmlUrl})?> forwardMemberFeedback(String feedbackId) async => null;

/// Signed-in Firebase uid, or null when Firebase is not running.
String? readCurrentMemberId() {
  try {
    if (Firebase.apps.isEmpty) return null;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) return null;
    return uid;
  } catch (_) {
    return null;
  }
}
