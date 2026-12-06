-- Queue state per Video, keyed by the slug its Vault file is named after (ADR 0002: the DB owns state).
-- 'proposed' = an Opportunity shown to the Founder, not yet picked; the rest is the spec's Video state machine.
CREATE TABLE videos (
  slug             TEXT PRIMARY KEY,
  kind             TEXT NOT NULL DEFAULT 'short' CHECK (kind IN ('short', 'long', 'clip')),
  state            TEXT NOT NULL CHECK (state IN ('proposed', 'approved', 'scripted', 'judged', 'gate1_approved',
                     'producing', 'checked', 'assembled', 'gate2_pending', 'gate2_approved', 'scheduled',
                     'failed', 'flagged', 'rejected')),
  folder           TEXT,            -- queue folder reconcile last put the file in; NULL = not placed yet
  rejection_reason TEXT,
  updated_at       TEXT NOT NULL DEFAULT (datetime('now'))
);

-- What is blocked for the Founder; open while resolved_at IS NULL.
CREATE TABLE attention (
  id          INTEGER PRIMARY KEY,
  slug        TEXT NOT NULL,
  message     TEXT NOT NULL,
  created_at  TEXT NOT NULL DEFAULT (datetime('now')),
  resolved_at TEXT
);
CREATE UNIQUE INDEX attention_open ON attention (slug, message) WHERE resolved_at IS NULL;
