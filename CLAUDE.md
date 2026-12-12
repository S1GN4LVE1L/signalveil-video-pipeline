# signalveil-video-pipeline

Human-gated video pipeline for Signalveil: RSS digest → scored opportunities → scripts → visuals/voice → checked, captioned videos → private scheduled YouTube uploads and TikTok inbox drafts. Plan: `plans/video-pipeline.md`. Step 1 (`bin/video-scripts.sh`) and the digest still live in `~/projects/rss-signalveil`.

## Agent skills

### Issue tracker

Issues and specs live in this repo's GitHub Issues (`gh` CLI). See `docs/agents/issue-tracker.md`.

### Triage labels

Default labels: needs-triage, needs-info, ready-for-agent, ready-for-human, wontfix. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.

## Working here

- Tests: `for t in tests/*_test.sh; do bash $t; done` (CI runs each). Mutation checks: `tests/mutations.sh` (CI runs it; one `m` line per guard). Review rules: `CODING_STANDARDS.md`.
- Sandbox: commit signing (1Password agent), `gh` and `todo` only work with the sandbox off. `$TMPDIR` differs in and out of the sandbox, so never share temp files between the two.
- Stage files by path, never `git add -A`: the untracked dotfiles (`.bashrc`, `.idea`, `.mcp.json`…) are sandbox placeholders.
- Every model call goes through `bin/sv-claude <worker>`; tests point `$CLAUDE` at a fake (sv-claude ignores PATH). `invariants_test.sh` fails on any other caller.
- Paths come from env: `VAULT`, `SV_STATE_DIR` (holds `opportunities.db`), `SV_MEDIA_DIR` (media per Video slug, on the second drive; only Markdown goes in the Vault), `SV_TODAY`, `SV_NOTIFY`, so tests run on a throwaway Vault, DB and media folder.
- One branch and PR per issue (`issue-N-<slug>`, body says `Closes #N`), merged with a merge commit.
- GitHub: the repo is `S1GN4LVE1L/signalveil-video-pipeline`; keep `gh auth switch -u S1GN4LVE1L` active (Actions on `nilhemdot` are billing-locked).
- After a push, wait on the run for that commit (`gh run list --commit <sha>`), not the latest run listed.
- `bin/feed-opportunities.sh` needs `$SV_STATE_DIR/entries/<date>.json` (written by rss-signalveil's `feed-digest.sh`) and `$SV_CONFIG_DIR/youtube-api` (mode 600); scoring weights and caps live in `config/scoring.json` (`SV_SCORING` overrides).
- Any URL from a feed or a model reply goes through `svdb.public_ip(url)` and `fetch(url, pin=ip)` (SSRF guard: public addresses, port 443, curl pinned); tests set `SV_RESOLVE` (`host=ip`, `*=ip`) as their DNS.
- vidIQ spend: reserve credits in `api_calls` (`api='vidiq_credits'`, the shared 60/day ledger) before each call; read the balance with the `balance` worker (input `balance`, fail closed).
- Kokoro (the draft and fallback voice): `bin/install-kokoro.sh` installs it into `~/.local/share/signalveil/kokoro` (uv, Python 3.12, kokoro 0.9.4, en_core_web_sm 3.8.0; needs `espeak-ng`); tests use a fake via `SV_KOKORO`.
- whisper.cpp (caption checks): `bin/install-whisper.sh` builds `whisper-cli` v1.9.6 and fetches `ggml-large-v3-turbo-q5_0.bin` into `~/.local/share/signalveil/whisper` (needs cmake and a C++ compiler); tests use a fake via `SV_WHISPER`.
- faster-whisper (word timings for caption checks): `bin/install-faster-whisper.sh` installs 1.2.1 into `~/.local/share/signalveil/faster-whisper` (uv venv, `av<16` because 1.2.1 uses an `av.open` argument PyAV 16 removed); the model downloads on first use; tests use a fake via `SV_FASTER_WHISPER`.
- `$SV_CONFIG_DIR/competitors.txt` (one `UC…` channel ID per line) must be mode 600 like every file there; `feed-opportunities.sh` runs `bin/competitors.py` (non-fatal) before `opportunities.py`.
- `tests/remotion_test.sh` renders `video/` fixtures and skips without `npm ci` in `video/` (CI installs it); npm and the render need the sandbox off (`node_modules` is unreadable in it). Higgsfield spend goes through `bin/shots.py` only: caps in `config/scoring.json` `higgsfield`, templates in `config/shots.json` (Higgsfield slots enum-only).
- `tests/mutations.sh` mutates HEAD in a throwaway worktree, so commit first; one agent per issue works in its own worktree (`../sv-worktrees/issue-N`). The fake claude in `opportunities_test.sh` picks a worker by `agents/<worker>.json` in its args.
