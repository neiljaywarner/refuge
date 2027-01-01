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

/// Compile-time opt-in for uploading `belong_saved_posts` through PowerSync
/// `/batch`.
///
/// Defaults to `false` until the pre-prod Serverpod gateway `POST /batch`
/// allowlist (`crud_gateway.dart` in `neiljaywarner/refuge-powersync-demo`)
/// supports `belong_saved_posts`; enabling uploads against a gateway that
/// rejects the table with HTTP 400/422 causes `GatewayPowerSyncConnector` to
/// treat the refusal as conclusive and drop queued bookmark writes.
const kSavedPostsUploadsEnabledDefine = bool.fromEnvironment(
  'SAVED_POSTS_UPLOADS_ENABLED',
  defaultValue: false,
);

/// One local schema for Feature Votes and Saved Posts.
///
/// PowerSync uploads one shared queue in order, so a table the gateway refuses
/// would block or conclusively drop queued writes. [savedPostsUploadsEnabled]
/// defaults to `false` (`Table.localOnly`) so local SQLite bookmarks persist
/// across reloads without entering `ps_crud` until the pre-prod gateway `/batch`
/// handler allows `belong_saved_posts`. Pass `true` (or build with
/// `--dart-define=SAVED_POSTS_UPLOADS_ENABLED=true`) once gateway `/batch`
/// support is live.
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
  ...preProdSampleTables,
]);
