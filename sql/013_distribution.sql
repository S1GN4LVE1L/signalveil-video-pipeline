-- #11 Gate 2 and Distribution. gate2_approved and scheduled are already in the videos state CHECK (010).
-- Packaging: drafted by bin/gate2.py, replaced by the Founder's checked frontmatter edits when Gate 2 is passed.
-- thumbnail: a file name in $SV_MEDIA_DIR/<slug>/ ('' lets YouTube pick a frame); publish_at: local 'YYYY-MM-DD HH:MM'.
CREATE TABLE packaging (
  slug       TEXT PRIMARY KEY REFERENCES videos(slug),
  title      TEXT NOT NULL,
  thumbnail  TEXT NOT NULL,
  publish_at TEXT NOT NULL,
  updated_at TEXT NOT NULL DEFAULT (datetime('now'))
);
-- One row per Video sent to YouTube, written before any byte is sent: its resumable session, then the id YouTube gave it.
-- The PRIMARY KEY makes a second session for the same Video fail, so no Video is inserted twice.
CREATE TABLE uploads (
  slug        TEXT PRIMARY KEY REFERENCES videos(slug),
  session_uri TEXT NOT NULL,
  video_id    TEXT,
  created_at  TEXT NOT NULL DEFAULT (datetime('now'))
);
