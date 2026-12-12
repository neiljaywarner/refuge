-- Per-member vote revisions. One member's revision must not discard another's.

ALTER TABLE feature_votes
  ADD COLUMN IF NOT EXISTS member_revisions TEXT NOT NULL DEFAULT '{}';
