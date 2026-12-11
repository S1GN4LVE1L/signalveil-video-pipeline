-- #10 assembly: one row per Short rendered to $SV_MEDIA_DIR/<slug>/final.mp4, with its checks [[name, ok], ...].
-- renderer: remotion, or ffmpeg when Remotion failed (why in fallback). A failed check Holds the Video (videos.hold).
CREATE TABLE assemblies (
  slug       TEXT PRIMARY KEY REFERENCES videos(slug),
  renderer   TEXT NOT NULL CHECK (renderer IN ('remotion', 'ffmpeg')),
  file       TEXT NOT NULL,
  fallback   TEXT,
  checks     JSON NOT NULL,
  created_at TEXT NOT NULL DEFAULT (datetime('now'))
);
