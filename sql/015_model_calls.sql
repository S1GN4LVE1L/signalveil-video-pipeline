-- One row per model call made through bin/sv-claude (written by lib/model_call.py). slug: the Video it was for, when the caller
-- set SV_SLUG. input_sha256: prompt and data together, so a changed prompt shows. model, tokens: NULL when the CLI gave none.
CREATE TABLE model_calls (
  id           INTEGER PRIMARY KEY,
  worker       TEXT NOT NULL,
  slug         TEXT,
  input_sha256 TEXT NOT NULL,
  model        TEXT,
  tokens_in    INTEGER,
  tokens_out   INTEGER,
  seconds      INTEGER NOT NULL,
  exit_code    INTEGER NOT NULL,
  ended_at     TEXT NOT NULL DEFAULT (datetime('now'))
);
