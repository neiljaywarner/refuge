import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:powersync/powersync.dart';
import 'package:refuge4serverpod/src/core/sync/saved_posts_sync_schema.dart';
import 'package:refuge4serverpod/src/features/reflections/data/powersync_local_reactions.dart';
import 'package:refuge4serverpod/src/features/reflections/domain/reaction_member.dart';

void main() {
  late PowerSyncDatabase database;
  late Directory tempDir;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('belong_local_reactions_');
    database = PowerSyncDatabase(
      schema: refugeSyncSchemaFor(),
      path: '${tempDir.path}/reactions.db',
    );
    await database.initialize();
  });

  tearDown(() async {
    await database.close();
    tempDir.deleteSync(recursive: true);
  });

  test('localReactionRowId encodes pipe characters', () {
    final id1 = localReactionRowId('a|b', 'c');
    final id2 = localReactionRowId('a', 'b|c');
    expect(id1, isNot(id2));
  });

  test(
    'saveLocalReactions and readLocalReactions round-trip without creating upload transaction',
    () async {
      const userId = 'user1';
      const targetId = 'post1';
      const reactions = {'like': 1};
      final reactionMembers = {
        'like': [ReactionMember(userId: userId, displayName: 'User 1', timestamp: DateTime.now())],
      };

      await saveLocalReactions(
        database: database,
        table: localPostReactionsTable,
        userId: userId,
        targetId: targetId,
        reactions: reactions,
        reactionMembers: reactionMembers,
      );

      final storedReactions = await readLocalReactions(
        database: database,
        table: localPostReactionsTable,
        userId: userId,
        targetId: targetId,
      );

      expect(storedReactions, isNotNull);
      expect(storedReactions?.reactions, reactions);
      expect(storedReactions?.reactionMembers, reactionMembers);
      expect(await database.getNextCrudTransaction(), isNull);
    },
  );

  test('Saving again overwrites previous reactions', () async {
    const userId = 'user1';
    const targetId = 'post1';
    const reactions = {'like': 1};
    final reactionMembers = {
      'like': [ReactionMember(userId: userId, displayName: 'User 1', timestamp: DateTime.now())],
    };

    await saveLocalReactions(
      database: database,
      table: localPostReactionsTable,
      userId: userId,
      targetId: targetId,
      reactions: reactions,
      reactionMembers: reactionMembers,
    );

    const newReactions = {'dislike': 1};
    final newReactionMembers = {
      'dislike': [ReactionMember(userId: userId, displayName: 'User 1', timestamp: DateTime.now())],
    };

    await saveLocalReactions(
      database: database,
      table: localPostReactionsTable,
      userId: userId,
      targetId: targetId,
      reactions: newReactions,
      reactionMembers: newReactionMembers,
    );

    final storedReactions = await readLocalReactions(
      database: database,
      table: localPostReactionsTable,
      userId: userId,
      targetId: targetId,
    );

    expect(storedReactions?.reactions, newReactions);
    expect(storedReactions?.reactionMembers, newReactionMembers);
  });

  test('Blank/whitespace userId or targetId is a no-op on save and returns null on read', () async {
    const userId = '  ';
    const targetId = 'post1';
    const reactions = {'like': 1};
    final reactionMembers = {
      'like': [ReactionMember(userId: userId, displayName: 'User 1', timestamp: DateTime.now())],
    };

    await saveLocalReactions(
      database: database,
      table: localPostReactionsTable,
      userId: userId,
      targetId: targetId,
      reactions: reactions,
      reactionMembers: reactionMembers,
    );

    final storedReactions = await readLocalReactions(
      database: database,
      table: localPostReactionsTable,
      userId: userId,
      targetId: targetId,
    );

    expect(storedReactions, isNull);
  });

  test('Corrupt JSON in SQLite data column returns null instead of throwing', () async {
    const userId = 'user1';
    const targetId = 'post1';
    const reactions = {'like': 1};
    final reactionMembers = {
      'like': [ReactionMember(userId: userId, displayName: 'User 1', timestamp: DateTime.now())],
    };

    await saveLocalReactions(
      database: database,
      table: localPostReactionsTable,
      userId: userId,
      targetId: targetId,
      reactions: reactions,
      reactionMembers: reactionMembers,
    );

    await database.execute(
      'UPDATE $localPostReactionsTable SET data = \'corrupt_json\' WHERE user_id = ? AND target_id = ?',
      [userId, targetId],
    );

    final storedReactions = await readLocalReactions(
      database: database,
      table: localPostReactionsTable,
      userId: userId,
      targetId: targetId,
    );

    expect(storedReactions, isNull);
  });
}
