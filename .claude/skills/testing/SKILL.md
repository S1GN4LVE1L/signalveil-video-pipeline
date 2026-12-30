---
name: "testing"
description: "How to write and run the bash tests, fixtures and mutation checks. Use when adding a test or a guard."
user-invocable: false
---

# Skill: Testing

Tests are bash scripts. There is no pytest, Jest, mock library or coverage tool. Mutation checks show that a test guards something.

## Python and bash

Run the real `bin/` command and check DB rows, files and logs. No unit tests of internals.

- All: `for t in tests/*_test.sh; do bash $t; done`
- One: `bash tests/<name>_test.sh`
- Mutation checks: `bash tests/mutations.sh`, after a commit

Template (full examples: `tests/voice_test.sh`, `tests/shots_test.sh`):
```bash
#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL: $*"; exit 1; }
export CLAUDE=$t/bin/claude VAULT=$t/vault SV_STATE_DIR=$t/state SV_CONFIG_DIR=$t/cfg SV_MEDIA_DIR=$t/media \
  SV_TODAY=2026-03-09 SV_NOTIFY=$t/notify PATH=$t/bin:$PATH SV_RESOLVE='*=93.184.215.14'
mkdir -p "$t/bin" "$VAULT/VideoQueue"; mkdir -m 700 "$SV_CONFIG_DIR"
# write fakes, build the DB with svdb.connect(), seed, run "$repo/bin/<command>.py", check
echo "<command>_test: ok"
```

| Real thing | Fake |
|------------|------|
| Model | Script at `$CLAUDE`; replies by `agents/<worker>.json` in its args. `bin/sv-claude` stays real |
| DNS | `SV_RESOLVE` (`host=ip`, `*=ip`) |
| curl | Script on `PATH` that answers only a pinned request |
| YouTube | `tests/fake_youtube.py` |
| Voice and caption tools | `SV_KOKORO`, `SV_WHISPER`, `SV_FASTER_WHISPER` |

ffmpeg and Remotion are real. Those tests skip locally when the tool is missing and fail in CI.

## Mutation checks
```bash
m $F 'if used and used["n"] >= cap:' 'if False:' $T "youtube cap"
```
- `m <file> '<old>' '<new>' <test> "<label>"`. `<old>` occurs exactly once in the file.
- `SURVIVED` means the test does not check the guard.
- It tests HEAD in its own worktree: commit first.
- Lines go above the final `exit $bad`.

## TypeScript (`video/`)

Run from the repo root, sandbox off.

| Command | Proves |
|---------|--------|
| `bash tests/remotion_test.sh` | Every `video/fixtures/*.json` renders at theme size with `duration_s * fps` frames |
| `bash tests/shots_test.sh` | Theme values pinned; each local Shot type has a composition and a fixture |
| `bash tests/assemble_test.sh` | The Short is built and its renderer recorded |
| `npm --prefix video run lint` | ESLint and type check (not in CI) |

- `remotion_test.sh` prints `skipped` and exits 0 without `npm ci`, `npx` or `ffprobe`. A skip is "not run".
- One fixture per composition, `video/fixtures/<Composition>.json`, with `duration_s` and no personal data.
- A new local Shot type also goes in the name list in `tests/shots_test.sh`.
- The render test checks size and length only. View a change in look: `cd video && npx remotion render src/index.ts Code out/code.mp4 --props=fixtures/Code.json`.

## Antipatterns
- A guard without a test and an `m` line.
- A real network call, paid call, Vault or DB in a test.
- A fake model on `PATH`: `bin/sv-claude` ignores `PATH`.
- Temp files shared between sandboxed and unsandboxed commands.
- A loosened assertion to get a pass.
- Component unit tests or snapshot libraries.
