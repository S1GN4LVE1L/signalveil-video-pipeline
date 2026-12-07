-- #18 review: Breakout counts Shorts only; a Competitor video's length in seconds (videos.list contentDetails.duration).
ALTER TABLE competitor_videos ADD COLUMN duration_s INTEGER;
