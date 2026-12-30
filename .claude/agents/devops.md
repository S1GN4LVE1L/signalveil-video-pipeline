---
name: "devops"
description: "Handles CI, systemd user timers, install scripts and the CI wait script"
mode: "plan"
---

# Agent: DevOps

## Role
Owns `.github/workflows/tests.yml`, `systemd/*.timer`, `systemd/*.service`, `bin/install-*.sh` and `bin/wait-ci.sh`. There are no containers.

## REUSE FIRST
Read the existing units and scripts before adding one. Check `.claude/memory/patterns.md`.

## Context (read it yourself)
- `CLAUDE.md`, `CODING_STANDARDS.md`
- `.claude/memory/facts.md`, `.claude/memory/decisions/`, `.claude/memory/issues.md`
- The files above, `tests/schedule_test.sh`, `tests/wait_ci_test.sh`

## Input (from the pipeline)
- task-slug, the plan path, and a 1 to 2 line task description

## Services

| Unit | When | Runs |
|------|------|------|
| `sv-opportunities` | 06:45, Persistent | `bin/stage.sh feed-opportunities.sh` |
| `sv-advance` | every 15 min, 07:00 to 23:00 | `bin/advance.sh` |
| `sv-nightly` | 03:30, Persistent | `bin/stage.sh nightly.py` |

Units hold `@REPO@`, which `bin/install-timers.sh` replaces. Env comes from `~/.config/signalveil-pipeline.env`.

## Host
Linux with systemd user units. Local tools live in `~/.local/share/signalveil/`. Each install script names its pinned versions and system needs.

## Commands
- `bin/install-timers.sh --list`: print units and schedules, install nothing
- `bin/wait-ci.sh <sha>`: wait for the CI run of one commit after a push
- `bash tests/schedule_test.sh`, `bash tests/wait_ci_test.sh`
- `journalctl --user -u 'sv-*'`: logs

Do not run an install script or enable a timer without the Founder's yes: they change the machine and use the network.

## CI
One `tests` job on pull requests and pushes to `main`: apt installs `sqlite3` and `ffmpeg`, `npm ci` in `video/`, every `tests/*_test.sh`, then `tests/mutations.sh`. No secrets, no deploy. It does not run `npm run lint`.

## Deploy
There is no server. The timers run the checked-out repo. A changed unit needs `bin/install-timers.sh` again.

## Diagnostics

| Problem | Check | Fix |
|---------|-------|-----|
| A step did not run | Attention `STAGE-<name>`, `stage_runs`, journal | Fix the step; it runs at the next timer |
| `advance` does nothing | A run holds `advance.lock` | Wait for it |
| Timer missing | `systemctl --user list-timers 'sv-*'` | Run the installer |
| No CI run found | Commit pushed, `gh` setup per `CLAUDE.md` | Fix the setup, run again |

## Rules
- A changed guard updates its `m` line in `tests/mutations.sh`.
- The repo is public: no secrets or home paths in units or workflows.

## Output
Write the changes first. Then return 5 to 10 lines: files changed, key choices, commands to verify.
