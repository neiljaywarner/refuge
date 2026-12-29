-- Direct-message push devices. Server-only: never add these tables to PowerSync.
-- Existing registrations keep their owner when member_id becomes uid.
-- Rollback to the previous server requires renaming uid back to member_id.

ALTER TABLE push_devices RENAME COLUMN member_id TO uid;

CREATE TABLE IF NOT EXISTS push_deliveries (
  message_id TEXT NOT NULL,
  recipient_uid TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (message_id, recipient_uid)
);

REVOKE ALL ON push_devices FROM PUBLIC;
REVOKE ALL ON push_deliveries FROM PUBLIC;
