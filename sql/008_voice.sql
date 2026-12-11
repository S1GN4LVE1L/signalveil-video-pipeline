-- #7 the Voiceover each Video was made with (spec story 27). Draft voices are never stored here.
CREATE TABLE voiceovers (
  slug       TEXT PRIMARY KEY REFERENCES videos(slug),
  provider   TEXT NOT NULL CHECK (provider IN ('vidiq', 'kokoro')),
  voice      TEXT NOT NULL,          -- vidIQ voiceId or Kokoro voice name
  file       TEXT NOT NULL,          -- under $SV_MEDIA_DIR/<slug>/
  credits    INTEGER NOT NULL DEFAULT 0,
  fallback   TEXT,                   -- why Kokoro is the final voice; NULL when vidIQ made it
  created_at TEXT NOT NULL DEFAULT (datetime('now'))
);
