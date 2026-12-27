import 'package:powersync/powersync.dart';

import 'feature_votes_sync_schema.dart';

/// Local `belong_saved_posts` table for private Save for Later bookmarks.
///
/// PowerSync stores the row key in `id`, written as
/// `'<encoded user_id>|<encoded post_id>'` so `|` inside either component
/// cannot collide two members' bookmarks.
/// `data` is the JSON snapshot stored under `users/{uid}/saved_posts/{postId}`.
const savedPostsSyncSchema = Schema([
  Table('belong_saved_posts', [
    Column.text('user_id'),
    Column.text('post_id'),
    Column.text('data'),
    Column.text('saved_at'),
  ]),
]);

/// Combined local schema so one PowerSync database can hold Feature Votes and Saved Posts.
final refugeSyncSchema = Schema([...featureVotesSyncSchema.tables, ...savedPostsSyncSchema.tables]);
