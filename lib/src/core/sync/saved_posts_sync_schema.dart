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

/// Pre-prod sample content tables mirrored from the pre-prod Postgres.
///
/// Read-only on the client: the sample seed writes them on the server, and the
/// pre-prod home feed shows them in a small panel outside production.
const preProdSampleTables = [
  Table('sanctuary_spaces', [
    Column.text('slug'),
    Column.text('title'),
    Column.text('description'),
    Column.integer('sort_order'),
    Column.text('created_at'),
  ]),
  Table('sanctuary_reflections', [
    Column.text('space_id'),
    Column.text('author_id'),
    Column.text('author_name'),
    Column.text('body'),
    Column.text('created_at'),
  ]),
  Table('sanctuary_comments', [
    Column.text('reflection_id'),
    Column.text('parent_comment_id'),
    Column.text('author_id'),
    Column.text('author_name'),
    Column.text('body'),
    Column.text('created_at'),
  ]),
];

/// One local schema for Feature Votes and Saved Posts.
///
/// PowerSync uploads one shared queue in order, so a table the gateway refuses
/// would block every later write. [savedPostsUploadsEnabled] defaults to `true`
/// so pre-prod (`belong-dev`) uploads `belong_saved_posts` through `/batch` and
/// bookmarks survive hard reloads across sessions. Pass `false` only when a
/// caller or test needs device-only bookmarks that stay out of `ps_crud`.
Schema refugeSyncSchemaFor({bool savedPostsUploadsEnabled = true}) => Schema([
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
  ...preProdSampleTables,
]);
