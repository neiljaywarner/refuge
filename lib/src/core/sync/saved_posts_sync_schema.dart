import 'package:powersync/powersync.dart';

import '../config/feature_votes_backend_mode.dart';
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
/// would block every later write. The pre-prod gateway `POST /batch` handler and the
/// member_private sync stream now carry `belong_saved_posts`, so pre-prod builds
/// that select `SAVED_POSTS_BACKEND=powersync` open it as a synced table (see
/// [savedPostsUploadsEnabledFor]). Everywhere else [savedPostsUploadsEnabled]
/// stays false: bookmarks stay in a local-only SQLite table and never enter the queue.
///
/// Local-only rows written before the switch are not copied into the synced table.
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
  // Care reactions stay on this device. A PATCH of another member's post would
  // be refused, and a refused PATCH must not delete the synced row.
  const Table.localOnly('belong_local_post_reactions', [
    Column.text('user_id'),
    Column.text('target_id'),
    Column.text('data'),
  ]),
  const Table.localOnly('belong_local_comment_reactions', [
    Column.text('user_id'),
    Column.text('target_id'),
    Column.text('data'),
  ]),
  ...preProdSampleTables,
  // Replies in sample threads are stored here so they survive reload (#1344).
  const Table('direct_messages', [
    Column.text('sender_id'),
    Column.text('recipient_id'),
    Column.text('sender_name'),
    Column.text('body'),
    Column.text('created_at'),
  ]),
]);

/// Whether the startup database opens `belong_saved_posts` as a synced table.
///
/// True only outside production when Saved Posts itself runs on PowerSync
/// (`SAVED_POSTS_BACKEND=powersync`), so a bookmark uploads through `/batch` and
/// syncs back to the same member in another browser. Production stays on Firestore.
bool savedPostsUploadsEnabledFor({
  required bool isProduction,
  required BackendMode savedPostsBackendMode,
}) => !isProduction && savedPostsBackendMode == .powersync;
