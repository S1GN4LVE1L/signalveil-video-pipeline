-- #9 caption checks: one row per Video whose Voiceover was transcribed and compared with its Script. The word list
-- [{word, start, end, p}] is at words (under $SV_MEDIA_DIR/<slug>/). Findings are JSON lists; any of them Holds the Video.
CREATE TABLE checks (
  slug        TEXT PRIMARY KEY REFERENCES videos(slug),
  transcriber TEXT NOT NULL CHECK (transcriber IN ('whisper.cpp', 'faster-whisper')),
  words       TEXT NOT NULL,
  differences JSON NOT NULL,  -- where the heard words differ from the Script's narration
  low_p       JSON NOT NULL,  -- heard words below checks.min_p, with their p
  people      JSON NOT NULL,  -- the Script's people, for the Founder to confirm their spelling
  created_at  TEXT NOT NULL DEFAULT (datetime('now'))
);
