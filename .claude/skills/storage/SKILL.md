---
name: "storage"
description: "SQLite schema, migration and query rules. Use when adding a table or column, writing SQL or changing lib/svdb.py."
user-invocable: false
---

# Skill: Storage

## Primary database
- SQLite, file `opportunities.db` in `$SV_STATE_DIR`.
- Driver: stdlib `sqlite3`, no ORM. Open it only with `svdb.connect()` in `lib/svdb.py` (autocommit, `sqlite3.Row`).
- Shell uses a `sql()` helper (see `bin/stage.sh`).

## Migrations
- Format: `sql/NNN_name.sql`, plain SQL.
- Create: add the next number. Never edit an applied file.
- Apply: any `svdb.connect()` runs files above `PRAGMA user_version`.
- Roll back: none. Restore a backup from `$SV_MEDIA_DIR/backups/` (`bin/nightly.py`).
- Status: `PRAGMA user_version`.
- Several statements: wrap them in `BEGIN;` and `COMMIT;`.
- A CHECK cannot be altered: rebuild the table as in `sql/010_shots.sql`.

## Column types

| Purpose | Type | Example |
|---------|------|---------|
| Key, text, state | TEXT, with CHECK for a fixed set | `videos.state` |
| Count, seconds | INTEGER | `api_calls.n` |
| Fractional credits, scores | REAL | `spend.credits` |
| Structured value | JSON | `scripts.script` |
| Time, UTC | TEXT, `DEFAULT (datetime('now'))` | `updated_at` |

## Indexes
- Add one for a query that filters a growing table.
- A partial unique index keeps one open row: `attention_open`.

## Naming

| Element | Convention | Example |
|---------|------------|---------|
| Tables | `snake_case`, mostly plural | `videos`, `stage_runs` |
| Columns | `snake_case` | `publish_at` |
| Video link | `slug ... REFERENCES videos(slug)` | `uploads.slug` |
| Indexes | table hint, then purpose | `opp_cluster` |

`connect()` sets no `PRAGMA foreign_keys`, so SQLite does not enforce `REFERENCES`.

## Queries
- Values use `?` or `:name`. f-strings insert only code constants or placeholder lists.
- State change: `UPDATE ... WHERE slug = ? AND state = ?` with the start state.
- Counters: `INSERT ... ON CONFLICT DO UPDATE`. Attention: `INSERT OR IGNORE`.
- Call `.fetchall()` before a loop that writes the same tables.
- No transaction across a model call or a fetch.
- `TODAY` is local, `datetime('now')` is UTC: compare with `'localtime'`.

## Files beside the DB
Media lives in `$SV_MEDIA_DIR/<slug>/`. The Vault holds Markdown only.

## Antipatterns
- `sqlite3.connect` instead of `svdb.connect()` in a command.
- SQL built from third-party text.
- State read from frontmatter (`docs/adr/0002-sqlite-owns-state-files-are-views.md`).
- A migration tested on the Founder's DB instead of a temp `SV_STATE_DIR`.
