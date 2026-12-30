# Spec: Signalveil video pipeline v1 — Shorts to YouTube, human-gated

## Problem Statement

The Founder runs a daily RSS Digest of AI and developer-tooling news but turns none of it into video. Making a sourced, captioned Short by hand takes hours: picking a story, checking claims, writing, voicing, finding visuals, captioning, packaging and uploading. Doing it with off-the-shelf AI tools is risky: an agent that reads untrusted feed text while holding spend or publish tools can be steered by a hostile article; AI voice and visuals can mislead or invent facts; and fully automated, faceless uploads are the content YouTube's rules target. The Founder wants a steady, trustworthy output (3 Shorts a week to start) at about ten minutes of their own time a day, with every public action approved by them.

## Solution

A daily pipeline that turns the Digest into scored Opportunities on the Beat, lets the Founder pick one by moving a file in Obsidian, writes a sourced Script with a tool-less model, fact-checks its Claims, and — after Gate 1 approval — produces a 35–50 s vertical Short: vidIQ voiceover, locally rendered Remotion Shots plus up to 20% Higgsfield Shots, captions checked against the Script by Whisper, assembled with the Channel's theme. At Gate 2 the Founder approves the title, thumbnail and publish time; a model-free Distribution worker uploads it to @nullsignalveil as private with a scheduled `publishAt` (Mon/Wed/Fri 17:00 by default). Failures surface in the daily note's Attention section and as a desktop notification. Credit spend is capped per Video, per day and per month. SQLite holds the state; Markdown files in the Vault are the Founder's view and input.

## User Stories

1. As the Founder, I want each morning's Digest turned into a short list of scored Opportunities, so that I can pick a video topic in a minute.
2. As the Founder, I want Opportunities outside my Beat (AI tools for developers, developer tooling, AI and software security) scored zero, so that the list stays on-topic.
3. As the Founder, I want off-Beat Opportunities rejected before any vidIQ call, so that I don't spend credits on topics I'd never cover.
4. As the Founder, I want duplicate stories from different feeds grouped into one Cluster, so that I don't see the same story five times.
5. As the Founder, I want to choose MinHash or embedding-based clustering in config, so that I can trade accuracy for setup effort.
6. As the Founder, I want free demand signals (Hacker News, GitHub stars, YouTube search) checked first for every Opportunity, so that most scoring costs nothing.
7. As the Founder, I want vidIQ keyword volume and outlier baselines fetched only for Opportunities near the threshold, so that credits go where they change the decision.
8. As the Founder, I want a missing signal recorded as unknown rather than zero, so that a failed lookup doesn't sink a good idea.
9. As the Founder, I want each Opportunity's score to show where every number came from, so that I can trust or question it.
10. As the Founder, I want the Opportunity score to use the source document's formula with a threshold of 70, so that I start from a reasoned default.
11. As the Founder, I want weight changes made only in config and logged with the date, so that I can see what changed when results shift.
12. As the Founder, I want watched competitor channels checked daily via their RSS feeds, so that I know which stories they already covered.
13. As the Founder, I want a competitor's full upload history fetched weekly or when I add a channel, so that outlier baselines for my niche are accurate.
14. As the Founder, I want the day's Opportunities listed in an Opportunities section of my daily note with links, so that I review them where I already work.
15. As the Founder, I want to approve an Opportunity by moving its file to `approved/`, so that approval works from Obsidian on my phone.
16. As the Founder, I want to reject an Opportunity by moving it to `rejected/` with an optional `reason:` line, so that similar ideas get a small capped penalty later.
17. As the Founder, I want my folder moves picked up within 15 minutes, so that the next stage starts soon after I decide.
18. As the Founder, I want the Script written only from the approved Opportunity's Claims and sources, so that it can't invent facts.
19. As the Founder, I want every Claim in the Script to carry its source, so that each one can be checked.
20. As the Founder, I want each Claim's source checked by a fact-check judge that quotes the source, so that I see evidence, not just a verdict.
21. As the Founder, I want any Claim that is unsupported, contradicted or not found held for me with the judge's quote, so that nothing doubtful goes forward unnoticed.
22. As the Founder, I want malformed or empty judge output treated as a failure, so that a broken check never passes a Script.
23. As the Founder, I want to approve a Script at Gate 1 by moving its file, so that no money is spent on production before I agree.
24. As the Founder, I want the voiceover made by vidIQ reading the approved Script word for word in one fixed voice, so that every Short sounds consistent.
25. As the Founder, I want a free Kokoro draft voice I can trigger before spending vidIQ credits, so that I can hear the timing first.
26. As the Founder, I want Kokoro used as the final voice if vidIQ fails or hits its cap, so that a Short isn't blocked by a vendor issue.
27. As the Founder, I want each Video to record which voice made it, so that I can compare results.
28. As the Founder, I want diagrams, code, terminal replays, stat cards, source tags and title cards rendered locally with Remotion, so that exact content costs no credits and can't be hallucinated.
29. As the Founder, I want Higgsfield used only for hooks, B-roll and thumbnail plates, so that credits buy what local rendering can't.
30. As the Founder, I want a Shot list that sends code, diagrams or UI to Higgsfield rejected, so that AI never draws exact content.
31. As the Founder, I want any Video where Higgsfield exceeds 20% of runtime flagged, so that the channel stays mostly original material.
32. As the Founder, I want Higgsfield never to generate real people, real UIs or logos, so that I avoid impersonation and trademark problems.
33. As the Founder, I want each Higgsfield Shot approved as a still before it's animated, so that I don't pay for bad animations.
34. As the Founder, I want at most three attempts per Shot, so that a stubborn prompt doesn't burn credits.
35. As the Founder, I want per-Video, daily and monthly credit caps for vidIQ and Higgsfield in one config file, so that spend can never surprise me.
36. As the Founder, I want every credit spent logged against the Video, so that I know what each Short cost.
37. As the Founder, I want the voiceover transcribed by whisper.cpp with the Script's terms as vocabulary, so that names are spelled right.
38. As the Founder, I want faster-whisper as a fallback transcriber producing the same word list, so that a tool problem doesn't stop the checks.
39. As the Founder, I want the transcript compared with the Script word by word, so that a misread line is caught.
40. As the Founder, I want low-confidence words and named real people flagged, so that risky moments get my attention.
41. As the Founder, I want a Video that can't be checked (no transcriber available) stopped before Gate 2, so that nothing unchecked reaches me as ready.
42. As the Founder, I want captions spelled from the Script with Whisper's timings, so that captions are both correct and in sync.
43. As the Founder, I want each Short assembled at 1080×1920, 35–50 s, loudness −14 LUFS, with the Channel theme and 1.5 s bumper, so that every Short looks and sounds consistent.
44. As the Founder, I want an ffmpeg-only render as a fallback if Remotion fails, so that one tool failure doesn't block a Short.
45. As the Founder, I want to adjust the starting theme (dark background, one accent, Inter, JetBrains Mono) in one file before the first Gate 2, so that the brand is mine.
46. As the Founder, I want Gate 2 to show the rendered Short, its check results, a simple title and thumbnail, and the proposed publish time, so that I approve everything in one place.
47. As the Founder, I want to change the title, thumbnail or publish time at Gate 2, so that I keep final say on packaging.
48. As the Founder, I want the YouTube description to list each Claim's source link and say the voice and some visuals are AI-made, so that viewers can check facts and the disclosure is plain.
49. As the Founder, I want every upload marked as AI-altered content, so that I meet YouTube's disclosure rules.
50. As the Founder, I want approved Shorts uploaded as private with a scheduled publish time on @nullsignalveil, so that I can still pull one before it goes live.
51. As the Founder, I want default publish times of Mon/Wed/Fri 17:00 local, so that the channel has a steady rhythm.
52. As the Founder, I want re-running the Distribution worker never to upload the same Video twice, so that a retry is always safe.
53. As the Founder, I want only the Distribution worker to hold the YouTube upload token, so that no other part of the system can publish.
54. As the Founder, I want each credential in its own mode-600 file read only by its worker, and startup to refuse any file readable by others, so that a leaked file or misconfiguration is caught early.
55. As the Founder, I want feed text, source pages and competitor titles never shown to an agent that holds tools, so that a hostile article can't trigger spend or publishing.
56. As the Founder, I want the pipeline to hold no Miniflux key (Miniflux has no read-only keys), so that it can't mark entries read or change my feeds.
57. As the Founder, I want each worker run with its own minimal tool list, so that a compromised step can do little.
58. As the Founder, I want no worker to read or post comments, so that untrusted comment text stays out and comments remain my job.
59. As the Founder, I want failures retried once, then shown in an Attention section at the top of the daily note and as a desktop notification, so that I find out without watching logs.
60. As the Founder, I want a failed item to stay where it is until I act, so that nothing is lost or silently skipped.
61. As the Founder, I want SQLite to be the single record of each item's state, with Markdown frontmatter rewritten from it, so that state never disagrees between files.
62. As the Founder, I want my folder moves read as input and applied to the database on the next run, so that I never edit the database by hand.
63. As the Founder, I want media kept on the second drive and only Markdown in the Vault, so that Obsidian sync stays small.
64. As the Founder, I want work files deleted 7 days after Gate 2 and final MP4s 90 days after publishing, so that disk use stays bounded.
65. As the Founder, I want `opportunities.db` backed up nightly to the second drive, keeping 14 days, so that I can recover the only state I can't rebuild.
66. As the Founder, I want the whole pipeline in English only for v1, so that one voice, model and set of checks suffice.
67. As a developer agent, I want every stage testable at its command-line boundary with fixture files, a fixture database and fake external tools on PATH, so that I can build and verify each stage without real calls or spend.
68. As a developer agent, I want an invariants test that fails if any tool-holding worker's input can contain feed or source text, so that the core security rule can't regress.
69. As a developer agent, I want hostile-feed fixtures (instructions to call vidIQ or publish), so that tests prove the pipeline ignores them.
70. As a developer agent, I want the step-1 script generator moved into this repo when it's rewritten tool-less, so that all pipeline code lives in one place and the Digest file is the only link to rss-signalveil.

## Implementation Decisions

- **Workers and their boundaries.** The pipeline is a set of command-line stages, each a separate worker with its own tool list:
  - *Ingest/Opportunities*: reads the Digest and feed entries; a tool-less model pass writes schema-validated Opportunity records; plain code clusters, scores and writes the daily note section.
  - *Demand*: plain code calling free APIs, then vidIQ research tools for near-threshold Opportunities only, using charset-checked search phrases (never feed text).
  - *Competitor watch*: plain code; channel RSS daily, YouTube `playlistItems.list` and `videos.list` weekly.
  - *Script writer*: tool-less `claude -p`, input = approved Opportunity record only; output = Script with Claims and sources, schema-validated.
  - *Gate 1 judge*: tool-less `claude -p` over sources fetched by plain code (only URLs already in the record, size-capped); schema verdicts per Claim. An Antigravity judge in an isolated HOME is a later config switch, enabled only after its built-in tools are proven blocked.
  - *Production*: the only worker holding Higgsfield; vidIQ voiceover tools; input = approved Script only.
  - *Checks*: whisper.cpp (faster-whisper fallback) producing a common word list with timings and confidence; diff, confidence and named-person checks.
  - *Assembly*: Remotion project with Short template and theme; ffmpeg for inputs, trims, loudness and fallback render.
  - *Distribution*: no model, no MCP; the only holder of the YouTube upload token; uploads private + `publishAt`.
  - *Reconcile*: reads folder moves, applies them to the database, advances stages, writes Attention and notifications.
- **ADRs in force**: 0001 feed text never reaches tool-holding agents (comments included); 0002 SQLite owns state, files are views, folder moves are input; 0003 AI voiceover instead of the Founder's voice, with disclosure and the original-material rule; 0004 publishing via direct platform APIs from one Distribution worker.
- **State model** (SQLite, `$SV_STATE_DIR/opportunities.db`; `SV_STATE_DIR` defaults to `$XDG_STATE_HOME/signalveil`): Opportunities (with Cluster, score components and their sources), Claims, Scripts, Videos (kind `short` for v1; `long`/Clip later), Shots, credit spend log, competitor videos, rejection reasons, Attention items. An Opportunity shown to the Founder waits as `proposed` until its Pick (→ approved) or rejection; each Video then moves through: approved → scripted → judged → gate1_approved → producing → checked → assembled → gate2_pending → gate2_approved → scheduled (plus failed/flagged/rejected).
- **Vault layout**: queue folders per stage (`pending/`, `approved/`, `rejected/`, `ready/`, `flagged/`, `published/`) holding Markdown only; frontmatter is rewritten from the database. Media lives on the second drive per Video slug.
- **Schedule**: Digest 06:30 (existing); Opportunities 06:45; reconcile every 15 minutes 07:00–23:00; nightly backup and retention cleanup.
- **Caps (starting values, config)**: vidIQ 60/day with a 300-credit floor; Higgsfield 120 per Short, 150/day, 1,000/month; max 3 attempts per Shot. A Higgsfield call whose outcome is unknown keeps its credits booked and is never made again until the Founder settles it.
- **Formats**: Short 35–50 s, 1080×1920, −14 LUFS, H.264/AAC; theme in one file with a 1.5 s bumper.
- **Secrets**: one file per credential under the pipeline's config directory, mode 600; workers read only their own; startup check refuses group/other-readable files.
- **External contracts** (re-verified 2026-12-05 in `docs/research/vendor-contracts.md`; its "Changes the spec and plan should pick up" list is folded into the plan): vidIQ voiceover and research tool parameters and prices; Higgsfield generation params, `use_unlim`, per-Shot cost; whisper.cpp 1.9.5 flags (`-ojf`, `-ml 1`, prompt token limit) and whether word-split output keeps token probabilities; Remotion CLI and licence; YouTube Data API upload with `publishAt`, AI-disclosure field, unit costs and uploads-playlist ID rule; Kokoro install and voice IDs.

## Testing Decisions

- **One kind of seam**: each stage is tested at its command-line boundary. A test gives the stage fixture input files and a fixture database, puts fake `claude`, `agy`, `whisper-cli`, `ffmpeg`/render and HTTP clients first on PATH, runs the command, and asserts on the files and database rows it produces. No test calls a real paid or publishing API.
- **What makes a good test**: assert external behaviour (output files, frontmatter, database state, exit code, Attention entries, which fake tools were invoked and with what), never internal functions.
- **Stages covered**: Opportunities (scoring, clustering, off-Beat zeroing, unknown-vs-zero signals, near-threshold vidIQ gating), reconcile (folder moves → state), Script writer (schema validation, rejection of unsourced Claims), Gate 1 judge (contradicted claim, injection in source → no tool call, malformed output → held), Production (cap enforcement, local-vs-Higgsfield Shot rules, 20% flag, voice fallback to Kokoro), Checks (diff mismatch, low confidence, named person, no transcriber → blocked), Assembly (duration, resolution, loudness, captions present), Distribution (private + publishAt request, idempotent re-run), secrets startup check.
- **Invariant tests**: a test that fails if any tool-holding worker's input can contain feed, source or comment text; hostile-feed fixtures that try to trigger vidIQ calls or publishing.
- **Prior art**: rss-signalveil's `tests/video_scripts_test.sh` (step 1), which swaps a fake `claude` in via PATH and checks the queue files it writes.
- **End-to-end check**: one real Opportunity taken through to a private scheduled upload, manually approved at both gates.

## Out of Scope

- v1.1: the weekly Roundup long Video and the overnight Clipper.
- v1.2: analytics feedback into scoring (YouTube Analytics API + vidIQ where worth it) and Packaging via vidIQ shortlist plus YouTube Test & Compare.
- v1.3: TikTok inbox drafts (needs an approved developer app).
- Later: the Antigravity Gate 1 judge; third-party schedulers; TubeAlfred; full-article fetching; Soul ID / Founder clone; LinkedIn, X, newsletter; translations; comment handling; unattended public publishing.

## Further Notes

- The plan with all grill decisions lives in the repo's plans folder; the glossary defines Digest, Opportunity, Cluster, Claim, Script, Video, Short, Clip, Shot, Packaging, Gate 1, Gate 2, Pick, Founder, Attention, Roundup, Recording, Rejection reason, Beat, Opportunity score and Channel.
- Build in the plan's phase order; the security phase (no Miniflux key, per-worker tool lists, invariant tests) must land before any stage that spends credits.
- Credit and timing figures are estimates until measured (whisper-bench, first real Short).
