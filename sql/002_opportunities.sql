-- Doc §B.5 verbatim (named 001_opportunities.sql there). state: Idea/Scored/Archived only; pick/reject lives in videos (ADR 0002).
CREATE TABLE opportunities (
  opp_id TEXT PRIMARY KEY,            -- sha256(canonical_url || cluster seed)
  cluster_id TEXT, entry_ids TEXT,    -- JSON array of Miniflux IDs
  record JSON NOT NULL,               -- validated opportunity record
  fulltext_ok INTEGER DEFAULT 0,
  demand_signals JSON, score REAL, score_breakdown JSON,
  state TEXT NOT NULL DEFAULT 'Idea', -- Content OS state machine
  first_seen TEXT NOT NULL, updated_at TEXT NOT NULL
);
CREATE INDEX opp_cluster ON opportunities(cluster_id);
CREATE TABLE seen_urls (canonical_url TEXT PRIMARY KEY, first_seen TEXT, opp_id TEXT);
-- additions for #4: the Opportunity a proposed Video came from; daily API call counts for caps.
ALTER TABLE videos ADD COLUMN opp_id TEXT REFERENCES opportunities(opp_id);
CREATE TABLE api_calls (day TEXT NOT NULL, api TEXT NOT NULL, n INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (day, api));
