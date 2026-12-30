# Project Facts

## Stack
languages: [python, typescript]
storage: [sqlite]
api: none

- python: stdlib scripts and bash wrappers (`bin/`, `lib/`, `sql/`).
- typescript: Remotion 4.0.549 and React 19 (`video/`).
- Tests: bash scripts at the command boundary. Commands are in `CLAUDE.md`.

## Key Paths
- Source: `bin/`, `lib/`, `video/src/`
- Tests: `tests/`
- Migrations: `sql/NNN_*.sql`, applied by `lib/svdb.py`
- Database: `$SV_STATE_DIR/opportunities.db`
- Terms: `GLOSSARY.md`. Review rules: `CODING_STANDARDS.md`. Plan: `plans/video-pipeline.md`.

## Active Decisions
- `docs/adr/0001-feed-text-never-reaches-tool-holding-agents.md`
- `docs/adr/0002-sqlite-owns-state-files-are-views.md`
- `docs/adr/0003-ai-voiceover-not-founder-voice.md`
- `docs/adr/0004-publish-via-direct-platform-apis.md`
- `.claude/memory/decisions/` holds small working notes only.

## Known Issues
None recorded.

## Last Updated
2026-12-30
