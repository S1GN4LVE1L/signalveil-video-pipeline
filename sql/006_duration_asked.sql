-- #18 leftovers: when videos.list was last asked for a Competitor video's duration, so an unanswered one is asked weekly, not daily.
ALTER TABLE competitor_videos ADD COLUMN duration_asked_at TEXT;
