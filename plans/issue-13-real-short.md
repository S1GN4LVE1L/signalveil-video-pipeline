# Plan: #13 One real Short end to end

Issue: GitHub #13. Take one real Opportunity through both gates to a private scheduled upload on @nullsignalveil, recording timings and credit use. Any deviation from the spec becomes a new issue.

Starts only after #11 (Gate 2 and upload) and #12 (schedule) are merged. Runs on the real Vault, DB and `SV_MEDIA_DIR`, by hand, one stage at a time through `bin/stage.sh` so every stage lands in `stage_runs`. Timers stay off until the run is done.

## Run status

- 2026-12-11: 0.1 and 0.1b done (`youtube-upload` token, `youtube-api` key). Step 1 ran: 22 Opportunities, vidIQ 15 credits, YouTube 41 units. Step 2 picked `cheap-bouncers-for-agent-tool-calls…`; step 3 Held it before Gate 1: sources on fewer than 2 domains. Every Opportunity that day had one domain (#35).
- Next: #35 option A (single-domain Opportunities are not shown), then more news feeds so stories arrive from 2+ domains; the Held Video is rejected and the run restarts at step 1 on a new Digest.

## Before the run (once)

| # | Who | What |
|---|---|---|
| 0.1 | **Founder** | YouTube OAuth: Cloud project, YouTube Data API v3, consent screen **In production**, Desktop client JSON at `$SV_CONFIG_DIR/youtube-client.json` (mode 600), then `! bin/youtube-auth.py`. |
| 0.1b | Claude (browser) | In the same Cloud project: an API key restricted to YouTube Data API v3, saved as `$SV_CONFIG_DIR/youtube-api` (mode 600). Without it scoring runs with no YouTube demand signal and the competitor watch fails. |
| 0.2 | Claude | `bin/install-kokoro.sh`, `bin/install-whisper.sh`, `bin/install-faster-whisper.sh` (already run on this machine; re-run is a no-op). `npm ci` in `video/`. |
| 0.3 | Claude | Read balances: vidIQ through the `balance` worker, Higgsfield through `mcp__higgsfield__balance`. Record both. Stop if vidIQ < 400 or Higgsfield < 150. |
| 0.4 | Claude | Back up `opportunities.db` (`sqlite3 .backup`) before the first real stage. |

## The run

| # | Stage | Who | What happens | Expected credits |
|---|---|---|---|---|
| 1 | Opportunities | Claude | `bin/feed-opportunities.sh` on today's Digest entries. | vidIQ: up to 60 (10 per phrase, shared daily cap 60) |
| 2 | **Pick** | **Founder** | Pick one Opportunity in the Feeds note. Prefer one whose sources are official docs or a changelog. | 0 |
| 3 | Script + judge | Claude | `stage.sh scripts`: writer, source fetch, judge. If Held, the Founder reads the hold and either sends it back once or picks again. | 0 (Claude only) |
| 4 | **Gate 1** | **Founder** | Read the Script and shot list; move it to `approved/`. Reconcile makes it `gate1_approved`. | 0 |
| 5 | Voiceover | Claude | `stage.sh voice`: vidIQ River. | vidIQ: 28 (≤1,000 chars); 56 if 1,000–2,000 |
| 6 | Shots: stills | Claude | `stage.sh shots`: local Shots plus Higgsfield stills (nano_banana_pro). | Higgsfield: 2 per still, about 4 |
| 7 | **Stills** | **Founder** | Look at the stills; move the file to `approved/`. | 0 |
| 8 | Shots: animate | Claude | `stage.sh shots`: animate (kling3_0_turbo, 1.5/s, max 20% of runtime ≈ 9 s). | Higgsfield: about 14; worst case 3 attempts ≈ 45; cap 120 |
| 9 | Caption checks | Claude | `stage.sh check`: whisper.cpp, then faster-whisper if it fails. If Held, the Founder confirms the words. | 0 |
| 10 | Assembly | Claude | `stage.sh assemble`: Remotion, −14 LUFS, checks. | 0 |
| 11 | Packaging | Claude | `stage.sh gate2`: title, thumbnail, publish time drafted. | 0 (Claude only) |
| 12 | **Gate 2** | **Founder** | Watch `final.mp4` on a phone; edit title/thumbnail/publish time if wanted; move to `approved/`. | 0 |
| 13 | Upload | Claude | `stage.sh distribute`: private, scheduled Mon/Wed/Fri 17:00, AI-made flag, sources in description. | YouTube quota: about 1,650 units of 10,000 |
| 14 | Report | Claude | Timings from `stage_runs`, credits from `api_calls` and `spend`, balances before and after; post on #13; file each deviation as an issue. | 0 |

**Expected total:** vidIQ about 90 (60 scoring + 28 voice), Higgsfield about 18 (worst case about 50, hard cap 120). The Founder can unschedule the video in YouTube Studio any time before the publish time.

**Founder steps:** 2-step verification on s1gn4lve1l@gmail.com and channel phone verification (before 0.1), 0.1 YouTube auth, 2 Pick, 4 Gate 1, 7 stills, 9 only if Held, 12 Gate 2.

## Open checks to settle on this run

From the to-do list (items 42, 45, 47) and earlier reports:

**Higgsfield (from #8)**
- [ ] The non-batch `generate_image` / `generate_video` tools work headless through `sv-claude production`.
- [ ] The real `jobs_wait` completed-job JSON matches what `bin/shots.py` parses.
- [ ] A worker timeout after submitting a job: does the retry pay twice? Compare `spend` with the Higgsfield transaction list.

**Voice and captions (from #7, #9, PR #30)**
- [ ] `checks.min_p` 0.15 holds on a real vidIQ River voiceover (it was set from one Kokoro clip).
- [ ] whisper.cpp reads the vidIQ MP3 directly; faster-whisper as fallback reads it too.
- [ ] Numbers in the narration (versions, percentages) produce no false differences.
- [ ] faster-whisper `hotwords` help with the Script's terms (compare one run with and without).

**Assembly (from #10)**
- [ ] Real Higgsfield clips and the real voiceover assemble within 35–50 s and −14 ±1 LUFS.
- [ ] Captions are readable on a phone (size, position, line breaks).

**Upload (from #11)**
- [ ] The resumable upload finishes and stores the video id before `scheduled`.
- [ ] `thumbnails.set` works on the channel (needs a verified phone number on the account).
- [ ] The scheduled time shows correctly in YouTube Studio, at 17:00 local time (the machine's timezone).

## Done when

- One real Short is private and scheduled on the Channel.
- Timings per stage and credits per service are in the #13 comment.
- Every unchecked box above is either ticked or filed as its own issue.
