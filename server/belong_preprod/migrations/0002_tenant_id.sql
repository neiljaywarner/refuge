-- Scope each existing table by tenant. Rows already stored stay belong.

ALTER TABLE dm_messages ADD COLUMN IF NOT EXISTS tenant_id TEXT NOT NULL DEFAULT 'belong';
ALTER TABLE dm_messages DROP CONSTRAINT IF EXISTS dm_messages_pkey;
ALTER TABLE dm_messages ADD PRIMARY KEY (tenant_id, id);

ALTER TABLE push_devices ADD COLUMN IF NOT EXISTS tenant_id TEXT NOT NULL DEFAULT 'belong';
ALTER TABLE push_devices DROP CONSTRAINT IF EXISTS push_devices_pkey;
ALTER TABLE push_devices ADD PRIMARY KEY (tenant_id, member_id);

ALTER TABLE push_outbox ADD COLUMN IF NOT EXISTS tenant_id TEXT NOT NULL DEFAULT 'belong';
ALTER TABLE push_outbox DROP CONSTRAINT IF EXISTS push_outbox_pkey;
ALTER TABLE push_outbox ADD PRIMARY KEY (tenant_id, id);

ALTER TABLE feature_votes ADD COLUMN IF NOT EXISTS tenant_id TEXT NOT NULL DEFAULT 'belong';
ALTER TABLE feature_votes DROP CONSTRAINT IF EXISTS feature_votes_pkey;
ALTER TABLE feature_votes ADD PRIMARY KEY (tenant_id, feature_id);

ALTER TABLE member_feedback ADD COLUMN IF NOT EXISTS tenant_id TEXT NOT NULL DEFAULT 'belong';
ALTER TABLE member_feedback DROP CONSTRAINT IF EXISTS member_feedback_pkey;
ALTER TABLE member_feedback ADD PRIMARY KEY (tenant_id, id);

ALTER TABLE client_session_audits ADD COLUMN IF NOT EXISTS tenant_id TEXT NOT NULL DEFAULT 'belong';
ALTER TABLE client_session_audits DROP CONSTRAINT IF EXISTS client_session_audits_pkey;
ALTER TABLE client_session_audits ADD PRIMARY KEY (tenant_id, id);

ALTER TABLE backup_rows ADD COLUMN IF NOT EXISTS tenant_id TEXT NOT NULL DEFAULT 'belong';
ALTER TABLE backup_rows DROP CONSTRAINT IF EXISTS backup_rows_pkey;
ALTER TABLE backup_rows ADD PRIMARY KEY (tenant_id, table_id, row_id);

ALTER TABLE account_deletions ADD COLUMN IF NOT EXISTS tenant_id TEXT NOT NULL DEFAULT 'belong';
ALTER TABLE account_deletions DROP CONSTRAINT IF EXISTS account_deletions_pkey;
ALTER TABLE account_deletions ADD PRIMARY KEY (tenant_id, member_id, flavor);
