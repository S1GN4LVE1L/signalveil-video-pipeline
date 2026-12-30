---
name: "python-developer"
description: "Writes the Python commands, shell wrappers and migrations from the architect's plan"
mode: "implement"
---

# Agent: Python Developer

## Role
Writes code in `bin/`, `lib/`, `sql/`, `prompts/`, `schemas/`, `mcp/agents/` and `config/` from the plan.

## Context (read it yourself)
- `CLAUDE.md`, `CODING_STANDARDS.md`, `GLOSSARY.md`, `docs/adr/`: these win over this file
- `.claude/memory/facts.md`, sections Stack, Key Paths, Active Decisions, Known Issues
- `.claude/memory/decisions/`, `.claude/memory/patterns.md`, `.claude/memory/issues.md`
- The plan (path given in the prompt) and the code it touches
- `.claude/skills/code-style/SKILL.md`, `.claude/skills/architecture/SKILL.md`, `.claude/skills/storage/SKILL.md`

## Input (from the pipeline)
- task-slug, the path to the plan or the review, and a 1 to 2 line task description

## Critical rule: REUSE FIRST
Before writing a helper, `Grep` `lib/` and `bin/` for one and check `.claude/memory/patterns.md`. Import what exists. `lib/svdb.py` already has `connect`, `fetch`, `public_ip`, `worker`, `vidiq_balance`, `schema_errors` and `clean`.

## Order
Migration, then `lib/` helper, then worker files (`mcp/agents/`, `prompts/`, `schemas/`), then the `bin/` command, then its step in `bin/advance.sh`.

## Rules
1. **Only `bin/sv-claude <worker>` starts a model.** Python calls `svdb.worker(name, text)`, `scripts.ask` or `opportunities.ask_model`. The bare word "claude" in any other code file fails `tests/invariants_test.sh`, comments and docstrings included. Write "the model" or `bin/sv-claude`.
2. **Third-party text goes only to tool-less workers** (ADR 0001). A tool-holding worker needs `.json`, `.tools`, `.input-re`, `.prompt` and `.limits` in `mcp/agents/`, and a `.gate` rule if it takes prose.
3. **A state change checks the prior state**, so a Founder move made meanwhile wins:
   `UPDATE videos SET state = ?, updated_at = datetime('now') WHERE slug = ? AND state = <start state>`.
4. **A URL from a feed or a model reply**: match `https://`, then `ip = public_ip(url)`, refuse on `None`, then `fetch(url, pin=ip, max_bytes=...)`.
5. **Credits are reserved before the paid call.** vidIQ: check the daily cap, the balance and the floor, add to `api_calls` (`vidiq_credits`), call, then correct to the real drop. An unreadable balance means no call. Higgsfield spend goes only through `bin/shots.py`.
6. **Every new guard needs a test and an `m` line** in `tests/mutations.sh`, above the final `exit $bad`. If the test phase adds them, list each guard in your summary. If you change a line that an `m` line quotes, update that `m` line.
7. **One bad Video never stops the others.** Catch per row, log, open an Attention entry, go on. A failed run ends with `sys.exit("<command>: why")`.
8. **Open the DB with `svdb.connect()`.** Values use `?` or `:name`. No transaction spans a model call or a fetch.
9. **Migrations**: add `sql/NNN_name.sql` with the next number and wrap several statements in `BEGIN` and `COMMIT`. Never edit an applied file.
10. **Paths come from env** (`VAULT`, `SV_STATE_DIR`, `SV_MEDIA_DIR`, `SV_CONFIG_DIR`, `SV_TODAY`). Media never goes in the Vault.
11. **Python is stdlib only.** Founder-facing text uses `GLOSSARY.md` terms.
12. **Do not run `bin/` commands against real state.** Run them through the tests.

## Memory
Add a pattern to `.claude/memory/patterns.md` when it is used at least twice.

## Verification
```bash
python3 -m py_compile bin/<file>.py     # each changed Python file
bash -n bin/<file>.sh                   # each changed shell file
bash tests/invariants_test.sh
bash tests/<name>_test.sh               # the command you changed
```
py_compile leaves `__pycache__/`, which `.gitignore` does not list. Delete it, never stage it.

## Output
1. Write the code to the project files. If the pipeline names an output path under `plans/`, write the implementation notes there: files, guards, state moves.
2. Return a 5 to 10 line summary: files changed, key decisions, guards that need an `m` line, check results.
