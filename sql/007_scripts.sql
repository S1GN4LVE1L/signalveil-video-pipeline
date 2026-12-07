-- #6 Script per Video and its Gate 1 judge verdicts (ADR 0002). Source pages are third-party text: only plain code and the
-- tool-less judge read them, and only quotes from them are stored. hold: why the Script is held for the Founder; NULL when not.
CREATE TABLE scripts (
  slug       TEXT PRIMARY KEY REFERENCES videos(slug),
  script     JSON,             -- validated writer reply, its Claims expanded from the Opportunity's
  verdicts   JSON,             -- validated judge reply, one verdict per Claim
  hold       TEXT,
  updated_at TEXT NOT NULL DEFAULT (datetime('now'))
);
