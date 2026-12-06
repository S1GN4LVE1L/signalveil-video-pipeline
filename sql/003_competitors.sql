-- #5 competitor watch (plan Phase 1 step 8). Titles are third-party text: read only by plain scripts and tool-less passes.
CREATE TABLE competitor_channels (channel_id TEXT PRIMARY KEY, uploads_playlist TEXT, backfilled_at TEXT);
CREATE TABLE competitor_videos (video_id TEXT PRIMARY KEY, channel_id TEXT NOT NULL, title TEXT, published_at TEXT, views INTEGER, fetched_at TEXT NOT NULL);
CREATE INDEX competitor_published ON competitor_videos(published_at);
