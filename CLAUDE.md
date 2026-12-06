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

- Tests: `bash tests/invariants_test.sh && bash tests/reconcile_test.sh` (CI runs both). Mutation-check guards with `tests/mutate.sh`. Review rules: `CODING_STANDARDS.md`.
- Sandbox: commit signing (1Password agent), `gh` and `todo` only work with the sandbox off. `$TMPDIR` differs in and out of the sandbox, so never share temp files between the two.
