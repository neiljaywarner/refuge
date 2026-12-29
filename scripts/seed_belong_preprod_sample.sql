-- Idempotent sample content for the Belong pre-prod Postgres (PowerSync source).
-- Pre-prod only. Never run against production.
--
-- Neutral author labels only: no personal names, no real member data, no secrets.
-- Safe to run more than once: every row uses a fixed id and upserts on conflict.
--
-- Feature votes and saved posts use DO NOTHING so existing rows are kept.
--
-- Saved posts belong to the synthetic pre-prod demo user `demo-preprod-member`,
-- the subject minted by `POST /api/auth/demo-token`. No Firebase user is involved.

\set ON_ERROR_STOP on
BEGIN;

CREATE TABLE IF NOT EXISTS sanctuary_spaces (
  id text PRIMARY KEY,
  slug text NOT NULL UNIQUE,
  title text NOT NULL,
  description text NOT NULL,
  sort_order integer DEFAULT 0 NOT NULL,
  created_at timestamptz DEFAULT now() NOT NULL
);
CREATE TABLE IF NOT EXISTS sanctuary_reflections (
  id text PRIMARY KEY,
  space_id text NOT NULL REFERENCES sanctuary_spaces(id),
  author_id text NOT NULL,
  author_name text NOT NULL,
  body text NOT NULL,
  created_at timestamptz DEFAULT now() NOT NULL
);
CREATE TABLE IF NOT EXISTS sanctuary_comments (
  id text PRIMARY KEY,
  reflection_id text NOT NULL REFERENCES sanctuary_reflections(id),
  parent_comment_id text REFERENCES sanctuary_comments(id),
  author_id text NOT NULL,
  author_name text NOT NULL,
  body text NOT NULL,
  created_at timestamptz DEFAULT now() NOT NULL
);

INSERT INTO sanctuary_spaces (id, slug, title, description, sort_order) VALUES
  ('space-notes', 'notes', 'Notes', 'Everyday notes and gentle encouragement.', 0),
  ('space-prayer', 'prayer', 'Prayer', 'Share prayer requests and quiet encouragement.', 1),
  ('space-study', 'study', 'Study', 'Read and reflect on Scripture together.', 2)
ON CONFLICT (id) DO NOTHING;

INSERT INTO sanctuary_reflections (id, space_id, author_id, author_name, body, created_at) VALUES
  ('belong-sample-reflection-01', 'space-notes', 'belong-sample-author-a', 'Community member',
   'Quiet morning with tea and a familiar playlist. Sharing in case someone else needs a slow start today.',
   '2026-12-20 14:00:00+00'),
  ('belong-sample-reflection-02', 'space-notes', 'belong-sample-author-b', 'Community member',
   'I brought my noise-reducing headphones to the grocery store this week. Small things can make a big difference.',
   '2026-12-21 16:30:00+00'),
  ('belong-sample-reflection-03', 'space-prayer', 'belong-sample-author-c', 'Community member',
   'Feeling worn out after a busy week of masking. Asking for prayer for rest and patience with myself.',
   '2026-12-22 02:15:00+00'),
  ('belong-sample-reflection-04', 'space-prayer', 'belong-sample-author-d', 'Group facilitator',
   'Praying for everyone who finds the holidays loud and unpredictable. You are welcome here exactly as you are.',
   '2026-12-23 18:00:00+00'),
  ('belong-sample-reflection-05', 'space-study', 'belong-sample-author-b', 'Community member',
   'Psalm 23 talks about quiet waters. What helps you find a quiet moment during a hectic day?',
   '2026-12-24 15:00:00+00'),
  ('belong-sample-reflection-06', 'space-study', 'belong-sample-author-a', 'Community member',
   'Reading slowly through the Gospels this month. Taking one short passage at a time has been restful.',
   '2026-12-25 17:45:00+00')
ON CONFLICT (id) DO NOTHING;

INSERT INTO sanctuary_comments (id, reflection_id, parent_comment_id, author_id, author_name, body, created_at) VALUES
  ('belong-sample-comment-01', 'belong-sample-reflection-01', NULL, 'belong-sample-author-b', 'Community member',
   'Thank you for sharing this. A slow start sounds lovely.', '2026-12-20 15:10:00+00'),
  ('belong-sample-comment-02', 'belong-sample-reflection-03', NULL, 'belong-sample-author-d', 'Group facilitator',
   'Praying for rest for you this week. No pressure to reply.', '2026-12-22 03:00:00+00'),
  ('belong-sample-comment-03', 'belong-sample-reflection-03', 'belong-sample-comment-02', 'belong-sample-author-c', 'Community member',
   'Thank you. That means a lot.', '2026-12-22 04:20:00+00'),
  ('belong-sample-comment-04', 'belong-sample-reflection-05', NULL, 'belong-sample-author-a', 'Community member',
   'A short walk outside and time with my cat help me reset.', '2026-12-24 16:05:00+00'),
  ('belong-sample-comment-05', 'belong-sample-reflection-05', NULL, 'belong-sample-author-c', 'Community member',
   'Sitting somewhere dim and quiet with a warm drink.', '2026-12-24 19:40:00+00'),
  ('belong-sample-comment-06', 'belong-sample-reflection-02', NULL, 'belong-sample-author-d', 'Group facilitator',
   'Headphones are a great idea. Thank you for the reminder.', '2026-12-21 18:00:00+00')
ON CONFLICT (id) DO NOTHING;

INSERT INTO feature_votes (id, votes, voter_ids, updated_at) VALUES
  ('planned-autistic-events', 3,
   '["belong-sample-author-a","belong-sample-author-b","belong-sample-author-c"]',
   '2026-12-25 12:00:00.000Z'),
  ('planned-google-sign-in', 2,
   '["belong-sample-author-b","belong-sample-author-d"]',
   '2026-12-25 12:00:00.000Z'),
  ('planned-native-store-apps', 4,
   '["belong-sample-author-a","belong-sample-author-b","belong-sample-author-c","belong-sample-author-d"]',
   '2026-12-25 12:00:00.000Z')
ON CONFLICT (id) DO NOTHING;

CREATE TABLE IF NOT EXISTS belong_posts (
  id text PRIMARY KEY,
  author_id text NOT NULL,
  space_key text NOT NULL,
  data text NOT NULL,
  created_at text NOT NULL
);
CREATE TABLE IF NOT EXISTS belong_comments (
  id text PRIMARY KEY,
  author_id text NOT NULL,
  post_id text NOT NULL,
  parent_comment_id text,
  data text NOT NULL,
  created_at text NOT NULL
);

INSERT INTO belong_posts (id, author_id, space_key, data, created_at) VALUES
  ('belong-sample-post-01', 'belong-sample-author-a', 'notes',
   json_build_object('id', 'belong-sample-post-01', 'authorId', 'belong-sample-author-a',
     'authorName', 'Community member', 'spaceKey', 'notes',
     'content', 'Quiet morning with tea and a familiar playlist. Sharing in case someone else needs a slow start today.',
     'timestamp', '2026-12-20T14:00:00.000Z')::text,
   '2026-12-20T14:00:00.000Z'),
  ('belong-sample-post-02', 'belong-sample-author-c', 'prayer',
   json_build_object('id', 'belong-sample-post-02', 'authorId', 'belong-sample-author-c',
     'authorName', 'Community member', 'spaceKey', 'prayer',
     'content', 'Feeling worn out after a busy week of masking. Asking for prayer for rest and patience with myself.',
     'timestamp', '2026-12-22T02:15:00.000Z')::text,
   '2026-12-22T02:15:00.000Z'),
  ('belong-sample-post-03', 'belong-sample-author-b', 'study',
   json_build_object('id', 'belong-sample-post-03', 'authorId', 'belong-sample-author-b',
     'authorName', 'Community member', 'spaceKey', 'study',
     'content', 'Psalm 23 talks about quiet waters. What helps you find a quiet moment during a hectic day?',
     'timestamp', '2026-12-24T15:00:00.000Z')::text,
   '2026-12-24T15:00:00.000Z')
ON CONFLICT (id) DO NOTHING;

INSERT INTO belong_comments (id, author_id, post_id, parent_comment_id, data, created_at) VALUES
  ('belong-sample-post-comment-01', 'belong-sample-author-b', 'belong-sample-post-01', NULL,
   json_build_object('id', 'belong-sample-post-comment-01', 'postId', 'belong-sample-post-01',
     'authorId', 'belong-sample-author-b', 'authorName', 'Community member',
     'content', 'Thank you for sharing this. A slow start sounds lovely.',
     'timestamp', '2026-12-20T15:10:00.000Z')::text,
   '2026-12-20T15:10:00.000Z'),
  ('belong-sample-post-comment-02', 'belong-sample-author-d', 'belong-sample-post-02', NULL,
   json_build_object('id', 'belong-sample-post-comment-02', 'postId', 'belong-sample-post-02',
     'authorId', 'belong-sample-author-d', 'authorName', 'Group facilitator',
     'content', 'Praying for rest for you. No pressure to reply.',
     'timestamp', '2026-12-22T03:00:00.000Z')::text,
   '2026-12-22T03:00:00.000Z'),
  ('belong-sample-post-comment-03', 'belong-sample-author-c', 'belong-sample-post-02', 'belong-sample-post-comment-02',
   json_build_object('id', 'belong-sample-post-comment-03', 'postId', 'belong-sample-post-02',
     'authorId', 'belong-sample-author-c', 'authorName', 'Community member',
     'content', 'Thank you. That means a lot.',
     'timestamp', '2026-12-22T04:20:00.000Z')::text,
   '2026-12-22T04:20:00.000Z')
ON CONFLICT (id) DO NOTHING;

INSERT INTO belong_saved_posts (id, user_id, post_id, data, saved_at)
SELECT
  'belong-sample-saved-' || 'demo-preprod-member' || '-' || s.n,
  'demo-preprod-member',
  s.post_id,
  json_build_object(
    'id', s.post_id,
    'authorName', s.author_name,
    'content', s.body,
    'spaceKey', s.space_key,
    'timestamp', s.posted_at,
    'isSaved', true,
    'savedAt', s.saved_at
  )::text,
  s.saved_at
FROM (VALUES
  ('01', 'belong-sample-reflection-05', 'Community member',
   'Psalm 23 talks about quiet waters. What helps you find a quiet moment during a hectic day?',
   '2026-12-26 14:00:00.000Z', 'study', '2026-12-24 15:00:00.000Z'),
  ('02', 'belong-sample-reflection-04', 'Group facilitator',
   'Praying for everyone who finds the holidays loud and unpredictable. You are welcome here exactly as you are.',
   '2026-12-26 14:05:00.000Z', 'prayer', '2026-12-23 18:00:00.000Z')
) AS s(n, post_id, author_name, body, saved_at, space_key, posted_at)
ON CONFLICT (id) DO NOTHING;

COMMIT;
