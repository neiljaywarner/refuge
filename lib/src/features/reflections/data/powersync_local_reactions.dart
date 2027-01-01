import 'dart:convert';

import 'package:powersync/powersync.dart';

import '../domain/reaction_member.dart';

/// Local-only reaction rows. They survive reload and never enter the upload queue.
const localPostReactionsTable = 'belong_local_post_reactions';
const localCommentReactionsTable = 'belong_local_comment_reactions';

String localReactionRowId(String userId, String targetId) =>
    '${Uri.encodeComponent(userId)}|${Uri.encodeComponent(targetId)}';

class const StoredReactions({
  required final Map<String, int> reactions,
  required final Map<String, List<ReactionMember>> reactionMembers,
});

Future<void> saveLocalReactions({
  required PowerSyncDatabase database,
  required String table,
  required String userId,
  required String targetId,
  required Map<String, int> reactions,
  required Map<String, List<ReactionMember>> reactionMembers,
}) async {
  final uid = userId.trim();
  final id = targetId.trim();
  if (uid.isEmpty || id.isEmpty) return;
  final payload = jsonEncode({
    'reactions': reactions,
    'reactionMembers': {
      for (final entry in reactionMembers.entries)
        entry.key: [for (final member in entry.value) member.toJson()],
    },
  });
  await database.execute(
    'INSERT OR REPLACE INTO $table (id, user_id, target_id, data) VALUES (?, ?, ?, ?)',
    [localReactionRowId(uid, id), uid, id, payload],
  );
}

Future<StoredReactions?> readLocalReactions({
  required PowerSyncDatabase database,
  required String table,
  required String userId,
  required String targetId,
}) async {
  final uid = userId.trim();
  final id = targetId.trim();
  if (uid.isEmpty || id.isEmpty) return null;
  try {
    final row = await database.getOptional('SELECT data FROM $table WHERE id = ?', [
      localReactionRowId(uid, id),
    ]);
    return _decode(row?['data']);
  } on Object {
    return null;
  }
}

StoredReactions? _decode(Object? raw) {
  if (raw is! String || raw.isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    final reactions = <String, int>{};
    final rawReactions = decoded['reactions'];
    if (rawReactions is Map) {
      for (final entry in rawReactions.entries) {
        final value = entry.value;
        if (value is num) reactions[entry.key.toString()] = value.toInt();
      }
    }
    final members = <String, List<ReactionMember>>{};
    final rawMembers = decoded['reactionMembers'];
    if (rawMembers is Map) {
      for (final entry in rawMembers.entries) {
        final list = entry.value;
        if (list is! List) continue;
        members[entry.key.toString()] = [
          for (final item in list)
            if (item is Map) ReactionMember.fromJson(Map<String, dynamic>.from(item)),
        ];
      }
    }
    return StoredReactions(reactions: reactions, reactionMembers: members);
  } on Object {
    return null;
  }
}
