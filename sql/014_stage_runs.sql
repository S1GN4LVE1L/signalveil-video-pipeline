-- #12: one row per try of a pipeline step run by bin/stage.sh (#13 reads the timings). exit_code NULL: still running, or killed.
CREATE TABLE stage_runs (
  id         INTEGER PRIMARY KEY,
  stage      TEXT NOT NULL,
  try        INTEGER NOT NULL CHECK (try IN (1, 2)),
  started_at TEXT NOT NULL DEFAULT (datetime('now')),
  ended_at   TEXT,
  exit_code  INTEGER
);
