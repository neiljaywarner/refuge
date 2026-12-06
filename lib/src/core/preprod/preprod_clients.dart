import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:http/http.dart' as http;

import '../../features/account_deletion/domain/account_deletion_exception.dart';
import '../../features/account_deletion/domain/account_deletion_record.dart';
import '../../features/messages/data/direct_message_mirror.dart';
import '../../features/messages/domain/stored_direct_message.dart';
import 'belong_preprod_config.dart';

typedef PreprodPost = Future<({int status, String body})> Function(
  Uri uri,
  Map<String, String> headers,
  String jsonBody,
);

/// Spare-copy writer used when the preprod flag is on. Firestore stays the
/// copy the phone reads.
class PreprodDirectMessageMirror implements DirectMessageMirror {
  PreprodDirectMessageMirror({
    this.config = BelongPreprodConfig.fromEnvironment,
    this.post,
    this.idTokenReader,
    http.Client? client,
  }) : _client = client;

  final BelongPreprodConfig config;
  final PreprodPost? post;
  final Future<String?> Function()? idTokenReader;
  final http.Client? _client;

  @override
  Future<void> copyMessage(StoredDirectMessage message) async {
    final target = config.uri('/api/v1/dm-mirror');
    if (!config.active || target == null) {
      throw StateError('direct message mirror skipped');
    }
    final token = await (idTokenReader ?? readPreprodFirebaseIdToken)();
    final payload = {
      'message': {'id': message.id, ...directMessageMirrorFields(message)},
      if (token != null && token.isNotEmpty) 'idToken': token,
    };
    final result = await _send(target, payload);
    if (result.status < 200 || result.status >= 300) {
      throw StateError('direct message mirror was not accepted');
    }
  }

  Future<({int status, String body})> _send(Uri uri, Map<String, Object?> body) {
    return sendPreprod(uri: uri, headers: config.headers, body: body, post: post, client: _client);
  }
}

/// Picks the spare-copy writer. Inactive builds keep the Appwrite function.
DirectMessageMirror selectDirectMessageMirror({
  BelongPreprodConfig config = BelongPreprodConfig.fromEnvironment,
  PreprodPost? post,
}) {
  if (config.active) {
    return PreprodDirectMessageMirror(
      config: config,
      post: post,
      idTokenReader: readPreprodFirebaseIdToken,
    );
  }
  return AppwriteFunctionDirectMessageMirror();
}

Future<void> preprodDirectMessagePush(
  Map<String, Object?> body, {
  BelongPreprodConfig config = BelongPreprodConfig.fromEnvironment,
  PreprodPost? post,
}) async {
  final target = config.uri('/api/v1/dm-push');
  if (!config.active || target == null) return;
  await sendPreprod(uri: target, headers: config.headers, body: body, post: post);
}

Future<void> preprodMirrorFeatureVote({
  required String featureId,
  required int votes,
  required bool userVoted,
  String? memberId,
  int revision = 0,
  BelongPreprodConfig config = BelongPreprodConfig.fromEnvironment,
  PreprodPost? post,
}) async {
  final target = config.uri('/api/v1/feature-votes');
  if (!config.active || target == null) return;
  await sendPreprod(
    uri: target,
    headers: config.headers,
    body: {
      'featureId': featureId,
      'votes': votes,
      'userVoted': userVoted,
      if (memberId != null && memberId.isNotEmpty) 'memberId': memberId,
      if (revision > 0) 'revision': revision,
    },
    post: post,
  );
}

Future<({int status, String body})> preprodStoreFeedback({
  required String sentiment,
  required String message,
  int? rating,
  String? memberId,
  BelongPreprodConfig config = BelongPreprodConfig.fromEnvironment,
  PreprodPost? post,
}) {
  final target = config.uri('/api/v1/feedback');
  if (!config.active || target == null) {
    return Future.value((status: 0, body: ''));
  }
  return sendPreprod(
    uri: target,
    headers: config.headers,
    body: {
      'sentiment': sentiment,
      'message': message,
      if (rating != null) 'rating': rating,
      if (memberId != null && memberId.isNotEmpty) 'memberId': memberId,
    },
    post: post,
  );
}

/// Records a soft delete without the email address.
class PreprodAccountDeletionSink implements AccountDeletionSink {
  PreprodAccountDeletionSink({this.config = BelongPreprodConfig.fromEnvironment, this.post});

  final BelongPreprodConfig config;
  final PreprodPost? post;

  @override
  String get name => 'preprod';

  @override
  Future<void> softDelete(AccountDeletionRecord record) async {
    await _post('delete', record.userId, record.flavor);
  }

  @override
  Future<bool> isSoftDeleted({required String userId, required String flavor}) async {
    final result = await _post('status', userId, flavor);
    if (result.status < 200 || result.status >= 300) return false;
    final decoded = jsonDecode(result.body);
    return decoded is Map && decoded['softDeleted'] == true;
  }

  @override
  Future<void> restore({
    required String userId,
    required String flavor,
    required DateTime restoredAt,
  }) async {
    await _post('restore', userId, flavor);
  }

  Future<({int status, String body})> _post(String action, String memberId, String flavor) async {
    final target = config.uri('/api/v1/account-deletion');
    if (!config.active || target == null) {
      throw const AccountDeletionSinkException('Preprod API is not configured.');
    }
    final result = await sendPreprod(
      uri: target,
      headers: config.headers,
      body: {'action': action, 'memberId': memberId, 'flavor': flavor},
      post: post,
    );
    if (action != 'status' && (result.status < 200 || result.status >= 300)) {
      throw const AccountDeletionSinkException('Preprod API could not save the deletion.');
    }
    return result;
  }
}

Future<String?> readPreprodFirebaseIdToken() async {
  try {
    if (Firebase.apps.isEmpty) return null;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;
    return await user.getIdToken();
  } catch (_) {
    return null;
  }
}

Future<({int status, String body})> sendPreprod({
  required Uri uri,
  required Map<String, String> headers,
  required Map<String, Object?> body,
  PreprodPost? post,
  http.Client? client,
}) async {
  final encoded = jsonEncode(body);
  final sender = post;
  if (sender != null) return sender(uri, headers, encoded);
  final httpClient = client ?? http.Client();
  try {
    final response = await httpClient
        .post(uri, headers: headers, body: encoded)
        .timeout(const Duration(seconds: 8));
    return (status: response.statusCode, body: response.body);
  } finally {
    if (client == null) httpClient.close();
  }
}
