-- Belong preprod tables. One statement per semicolon. Idempotent.

CREATE TABLE IF NOT EXISTS dm_messages (
  id TEXT PRIMARY KEY,
  thread_id TEXT NOT NULL,
  sender_id TEXT NOT NULL,
  sender_name TEXT NOT NULL,
  recipient_ids TEXT NOT NULL,
  recipient_names TEXT NOT NULL,
  participant_ids TEXT NOT NULL,
  subject TEXT NOT NULL DEFAULT '',
  content TEXT NOT NULL,
  sent_at TIMESTAMPTZ NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_dm_messages_thread ON dm_messages (thread_id);

CREATE INDEX IF NOT EXISTS idx_dm_messages_sent_at ON dm_messages (sent_at DESC);

CREATE TABLE IF NOT EXISTS push_devices (
  member_id TEXT PRIMARY KEY,
  enabled BOOLEAN NOT NULL,
  schedule TEXT NOT NULL,
  fcm_token TEXT NOT NULL DEFAULT '',
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS push_outbox (
  id TEXT PRIMARY KEY,
  message_id TEXT NOT NULL,
  recipient_id TEXT NOT NULL,
  body TEXT NOT NULL,
  quiet BOOLEAN NOT NULL,
  status TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_push_outbox_message ON push_outbox (message_id);

CREATE TABLE IF NOT EXISTS feature_votes (
  feature_id TEXT PRIMARY KEY,
  votes INTEGER NOT NULL,
  voter_ids TEXT NOT NULL,
  revision BIGINT NOT NULL DEFAULT 0,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS member_feedback (
  id TEXT PRIMARY KEY,
  member_id TEXT,
  sentiment TEXT NOT NULL,
  message TEXT NOT NULL,
  rating INTEGER,
  forward_status TEXT NOT NULL DEFAULT 'stored',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS client_session_audits (
  id TEXT PRIMARY KEY,
  end_token_hash TEXT NOT NULL,
  city TEXT,
  timezone TEXT NOT NULL,
  locale TEXT,
  os_name TEXT NOT NULL,
  os_version TEXT,
  app_version TEXT NOT NULL,
  app_build TEXT,
  platform TEXT NOT NULL,
  session_started_at TIMESTAMPTZ NOT NULL,
  session_ended_at TIMESTAMPTZ
);

CREATE TABLE IF NOT EXISTS backup_rows (
  table_id TEXT NOT NULL,
  row_id TEXT NOT NULL,
  source_path TEXT,
  source_id TEXT,
  source_updated_at TEXT,
  mirrored_at TEXT,
  payload TEXT NOT NULL,
  PRIMARY KEY (table_id, row_id)
);

CREATE TABLE IF NOT EXISTS account_deletions (
  member_id TEXT NOT NULL,
  flavor TEXT NOT NULL,
  soft_deleted BOOLEAN NOT NULL,
  deleted_at TIMESTAMPTZ,
  restored_at TIMESTAMPTZ,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (member_id, flavor)
);
