import 'package:powersync/powersync.dart';

import 'feature_votes_sync_schema.dart';

/// Local `belong_saved_posts` table for private Save for Later bookmarks.
///
/// PowerSync stores the row key in `id`, written as
/// `'<encoded user_id>|<encoded post_id>'` so `|` inside either component
/// cannot collide two members' bookmarks.
/// `data` is the JSON snapshot stored under `users/{uid}/saved_posts/{postId}`.
const _savedPostsTable = 'belong_saved_posts';

const _savedPostsColumns = [
  Column.text('user_id'),
  Column.text('post_id'),
  Column.text('data'),
  Column.text('saved_at'),
];

/// One local schema for Feature Votes and Saved Posts.
///
/// PowerSync uploads one shared queue in order, so a table the gateway refuses
/// would block every later write. Until the gateway accepts
/// `belong_saved_posts`, leave [savedPostsUploadsEnabled] false: bookmarks stay
/// durable in a local-only SQLite table and never enter that queue.
///
/// Local-only rows are not carried over when the flag turns on. The server slice
/// that enables it must copy them.
Schema refugeSyncSchemaFor({bool savedPostsUploadsEnabled = false}) => Schema([
  ...featureVotesSyncSchema.tables,
  savedPostsUploadsEnabled
      ? const Table(_savedPostsTable, _savedPostsColumns)
      : const Table.localOnly(_savedPostsTable, _savedPostsColumns),
  const Table('belong_posts', [
    Column.text('author_id'),
    Column.text('space_key'),
    Column.text('data'),
    Column.text('created_at'),
  ]),
  const Table('belong_comments', [
    Column.text('author_id'),
    Column.text('post_id'),
    Column.text('parent_comment_id'),
    Column.text('data'),
    Column.text('created_at'),
  ]),
]);
