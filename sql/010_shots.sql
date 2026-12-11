-- #8 Shots. videos gains the Stills states (story 33): rebuilt, since a CHECK can't be altered; every row, opp_id and hold kept.
-- New table first, old one dropped, new one renamed: scripts and voiceovers keep pointing at "videos".
BEGIN;
CREATE TABLE videos_new (
  slug             TEXT PRIMARY KEY,
  kind             TEXT NOT NULL DEFAULT 'short' CHECK (kind IN ('short', 'long')),
  state            TEXT NOT NULL CHECK (state IN ('proposed', 'approved', 'scripted', 'judged', 'gate1_approved',
                     'stills_pending', 'stills_approved', 'producing', 'checked', 'assembled', 'gate2_pending', 'gate2_approved',
                     'scheduled', 'failed', 'flagged', 'rejected')),
  folder           TEXT,
  rejection_reason TEXT,
  updated_at       TEXT NOT NULL DEFAULT (datetime('now')),
  opp_id           TEXT REFERENCES opportunities(opp_id),
  hold             TEXT
);
INSERT INTO videos_new (slug, kind, state, folder, rejection_reason, updated_at, opp_id, hold)
  SELECT slug, kind, state, folder, rejection_reason, updated_at, opp_id, hold FROM videos;
DROP TABLE videos;
ALTER TABLE videos_new RENAME TO videos;

-- One row per Shot of a Video's Script (n = its place in the Shot list). renderer: local or higgsfield, from its type;
-- a Higgsfield Shot that fell back to a local card is local, with why in fallback. Media under $SV_MEDIA_DIR/<slug>/.
CREATE TABLE shots (
  slug       TEXT NOT NULL REFERENCES videos(slug),
  n          INTEGER NOT NULL,
  renderer   TEXT NOT NULL CHECK (renderer IN ('local', 'higgsfield')),
  still_job  TEXT,             -- Higgsfield job id of the approved-to-be Still; the animation starts from it
  still_file TEXT,
  clip_file  TEXT,
  fallback   TEXT,
  PRIMARY KEY (slug, n)
);
-- Every Higgsfield call (story 36): credits reserved before it, corrected to what the reply says it cost. Attempts are counted here.
CREATE TABLE spend (
  id         INTEGER PRIMARY KEY,
  slug       TEXT NOT NULL,
  shot       INTEGER NOT NULL,
  step       TEXT NOT NULL CHECK (step IN ('still', 'animation')),
  credits    REAL NOT NULL,
  job_id     TEXT,
  created_at TEXT NOT NULL DEFAULT (datetime('now'))
);
COMMIT;
