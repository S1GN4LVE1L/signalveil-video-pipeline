---
name: "architecture"
description: "Project structure, data flow and design rules of the video pipeline. Use when planning or reviewing a change that spans commands, workers, states or video/."
user-invocable: false
---

# Skill: Architecture

## Stack
- Python stdlib scripts and bash wrappers. No package manifest, ORM or container.
- TypeScript: Remotion 4.0.549 and React 19 in `video/`.
- SQLite (`opportunities.db`). No cache or queue service.
- Schedule: systemd user timers. CI: GitHub Actions.

## Structure
```
bin/        one command per pipeline step, sv-claude, install scripts
lib/        shared helpers: svdb.py, shotlist.py, approved.py, secrets.sh
sql/        numbered migrations
mcp/agents/ files of the tool-holding workers
prompts/    worker prompts
schemas/    JSON schemas for model replies
config/     scoring.json (weights, caps), shots.json (Shot templates)
video/      Remotion Shots and the Short
tests/      bash tests and mutation checks
systemd/    timers and services
```

## Dependency chain
```
systemd timer -> bin/advance.sh -> bin/stage.sh -> bin/<step> -> lib/ -> SQLite
                                                   bin/<step> -> bin/sv-claude -> model
                                        bin/assemble.py -> video/ (ffmpeg if it fails)
```
Before the Founder's Pick: `bin/feed-opportunities.sh` runs `bin/competitors.py`, then `bin/opportunities.py`.
After it, `bin/advance.sh` runs reconcile, scripts, voice, shots, check, assemble, gate2, distribute.

## Wiring
There is no dependency injection. Env vars swap the real thing for a fake: `VAULT`, `SV_STATE_DIR`, `SV_CONFIG_DIR`, `SV_MEDIA_DIR`, `SV_TODAY`, `SV_NOTIFY`, `CLAUDE`. Each command's docstring lists its own.

## Commands instead of routes
There are no HTTP endpoints. A command's contract is its docstring, args, exit code, the state it changes and the files it writes.

## Key abstractions
- `svdb.connect()`: opens the DB and applies migrations.
- `bin/sv-claude <worker>`: the only way to start a model.
- `svdb.public_ip(url)` then `fetch(url, pin=ip)`: the SSRF guard.
- `videos.state`: the Video state machine. `bin/reconcile.py` alone moves files between queue folders.
- `attention` table: what waits on the Founder.

## Patterns
- The DB owns state; Markdown is a view (`docs/adr/0002-sqlite-owns-state-files-are-views.md`).
- Third-party text reaches only tool-less workers (`docs/adr/0001-feed-text-never-reaches-tool-holding-agents.md`).
- Publishing goes through `bin/distribute.py` only (`docs/adr/0004-publish-via-direct-platform-apis.md`).
- Voiceover rules: `docs/adr/0003-ai-voiceover-not-founder-voice.md`.
- Each state UPDATE checks the start state.
- One bad Video does not stop the others.
- Credits are reserved before a paid call.

## Antipatterns
- Reading state back from Markdown, except the Founder's moves and Gate 2 Packaging keys.
- A model started outside `bin/sv-claude`.
- A second copy of a helper in `lib/`.
- A transaction held across a model call or a fetch.
- Media written to the Vault.
- A new step missing from `bin/advance.sh`.
