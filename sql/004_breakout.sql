-- #18 Breakout baseline: each Competitor's median views over its Competitor videos with known views, and where it came from.
ALTER TABLE competitor_channels ADD COLUMN median_views REAL;
ALTER TABLE competitor_channels ADD COLUMN median_source TEXT;
