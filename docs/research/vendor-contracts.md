# Vendor contracts: re-verification (2026-12-05)

Checks the "External contracts to re-verify before building" list in `specs/video-pipeline.md` and the matching claims in `plans/video-pipeline.md`.
Status per claim: **VERIFIED**, **CHANGED** (with the correct value) or **UNVERIFIABLE**.
MCP sources are the live tool schemas loaded in Claude Code on 2026-12-05 (`mcp__<server>__<tool>`). Only free, read-only calls were made: `vidiq_balance`, `vidiq_voiceover_list_voices`, Higgsfield `models_explore`, `estimate_video_cost` and `estimate_image_cost`. Nothing was generated or charged.

## 1. vidIQ MCP

| Claim | Status | Finding | Source |
|---|---|---|---|
| `vidiq_voiceover_generate(voiceId, script ≤5000 chars \| scriptLines)` | VERIFIED, with details | `voiceId` is required. You pass `script` (max 5000 chars) **or** `scriptLines`, never both. `scriptLines` takes up to 50 lines, 5000 chars each and 20,000 in total, and returns `lines[]` with `audioUrl` and `startSeconds` per line plus a joined `audioUrl`. Optional `output`: `url_only` (default) or `url_and_audio`. | schema `mcp__vidiq__vidiq_voiceover_generate` |
| Reads the exact text | VERIFIED, with a caveat | Bracketed audio tags (e.g. `[whispers]`) are acted out, not read aloud, and they count toward the length. The Script must not contain square-bracketed words unless they are meant as tags. | same schema |
| Async, polled with the free `vidiq_job_poll` | VERIFIED | A short script often finishes within the call: `result` then already holds the duration, character count and MP3 URL, so don't poll. Otherwise poll `vidiq_job_poll(mcpJobId)` until `completed` (costs 0). Failed or expired jobs are refunded automatically; check `refunded`. | schemas `vidiq_voiceover_generate`, `mcp__vidiq__vidiq_job_poll` |
| ≤28 credits per started 1,000 chars | VERIFIED | "every 1,000 characters of script, or part of them, costs at most 28 credit(s)". Charged on submit and refunded on failure. `scriptLines` is charged on the combined length. | schema `vidiq_voiceover_generate` |
| 21 English ElevenLabs voices | VERIFIED | `language:"en"` returns 21 voices with `isCustom:false`. Fields: `voiceId, name, accent, gender, category, description, previewUrl, language`. Accents: 15 American, 5 British, 1 Australian. Previews are hosted on ElevenLabs. Narration candidates include `River` (neutral, SAz9YHcvj6GT2YYXdXww), `Daniel` (British broadcaster, onwK4e9ZLuTAKqWW03F9), `Brian` (nPczCjzI2devNBz1zQrb) and `Eric` (cjVigY5qzO86Huf0OWal). Pass `language` explicitly: without it, the list is in short form. | live call `vidiq_voiceover_list_voices(language:"en")` (0 credits) |
| `vidiq_voiceover_list_voices` is free | VERIFIED | "Cost: 0 credit(s) per call". Optional params: `language`, `sampleText`. | schema |
| `vidiq_keyword_research` costs ~5 | VERIFIED: exactly 5 per call | Params: `keyword` (≤150 chars, required for `research`), `mode` (`research` default, `questions`, `matching_terms`, `country_search`, `country_top`, `rising`, `rising_vph`), `country`, `language`, `limit` (default 20, max 100 outside rising), `includeRelated`, `minVolume`, `maxCompetition`, `maxWords`, `niche`/`channelId`/`topic` (rising only), `userGoal`. `rising_vph` is charged separately. | schema `mcp__vidiq__vidiq_keyword_research` |
| `vidiq_outliers` costs ~5 | VERIFIED: exactly 5 per call | Params: `keyword` (≤500 chars), `seedVideoId` (cannot be combined with `keyword`), `channelIds` (≤50), `contentType` (`long` default, **`short` for Shorts**: set this), `language`, `publishedWithin`, `limit` (default 20, max 100), `minViews`/`maxViews`, `minSubscribers`/`maxSubscribers`, `minOutlierScore`, `minVph`, `minEngagementRate`, `sort`, `trendCategories`, `requireAllTitleTerms`, `hasAiLabel`, `userGoal`. Each result has a breakout score. | schema `mcp__vidiq__vidiq_outliers` |
| `vidiq_balance` is free | VERIFIED | Costs 0. Returns `type, totalCredits, renewableCredits, maxRenewableCredits, renewableResetsAt, addOnCredits, maxAddOnCredits`, where totalCredits = renewable + addOn. On 2026-12-05 the account had 1,792 total credits (2,000-credit renewable plan, resets 2026-12-29). | schema plus live call |

Note for the spec: on this plan, the 300-credit floor and the 60-credit daily cap allow about 12 research calls a day, or 2 voiceovers of up to 1,000 chars. A 45 s Short is about 110–130 words, roughly 700–800 chars, so one voiceover costs ≤28 credits.

## 2. Higgsfield MCP

| Claim | Status | Finding | Source |
|---|---|---|---|
| `generate_video` / `generate_video_batch` params `model, duration, aspect_ratio, medias, use_unlim, generate_audio` | VERIFIED, with details | Common params: `model` (default `auto`, which maps to `seedance_2_5`), `duration` (int seconds; out-of-range values are clamped or rounded to the nearest allowed), `aspect_ratio` (`9:16` for Shorts, or `width`/`height`), `medias[]` (`{value, role}`, where value is a media_id or job_id and **never an https URL**; roles depend on the model, e.g. `start_image`, `end_image`, `image_references`), `use_unlim`, `use_free_gens`, `folder_id`, `prompt` (string or `{ref}`), `count` (1–4; fixed at 1 in batch). Model-specific params such as `generate_audio` and `resolution` go in the same `params` object (`additionalProperties`). Batch: `requests[]` holds 1–12 items `{index, params}`, opens no widget, and does not accept `get_cost`. | schemas `mcp__higgsfield__generate_video`, `mcp__higgsfield__generate_video_batch` |
| `use_unlim:false` must be explicit | VERIFIED | If `use_unlim` is omitted and the account holds an unlim allowance covering the model, the tool **submits nothing** and returns `unlim_choice`, a question meant for the user. Headless runs must pass `use_unlim:false`. The account currently shows `unlim.available:false`. | schema `generate_video` (`use_unlim`); `models_explore` response |
| `estimate_video_cost` → `quote_ref` | VERIFIED | Free: submits no job and opens no widget. Returns `{cost:{credits, credits_exact}, quote_ref:"quote:<id>"}`. To generate exactly the quoted request, pass `params:{"ref":"<quote_ref>"}`. A quote does not check that the request is ready to generate. | schema plus live calls |
| Clips ≤30 s on `seedance_2_5` | VERIFIED | `seedance_2_5`: duration 4–30 s (default 5); resolution 480p/720p/1080p/4k (default 720p); `generate_audio` default **true**; 9:16 supported; `supports_unlim:true`. | `models_explore(action:list, type:video)` |
| `generate_audio:false` for silent B-roll | VERIFIED as a param; no price effect | At 720p, a 5 s 9:16 `seedance_2_5` clip quotes 35 credits with and without `generate_audio:false`. | live `estimate_video_cost` |
| `jobs_wait` result fields | VERIFIED in part (from the schema only) | Takes `jobs[]` (1–12 `{index, job_id}`) and `timeout_seconds` (≤15, default 15). Returns "compact indexed statuses and result URLs", `all_terminal`, and `poll_after_seconds` when not all are terminal. Failed, `nsfw` or `ip_detected` jobs may carry `error`. **The exact JSON field names of a completed job were not observed**, because that needs a real job. Capture them from the first real run before writing the parser. | schema `mcp__higgsfield__jobs_wait` |

Per-Shot cost, from live `estimate_video_cost` quotes with `aspect_ratio:"9:16"` and `use_unlim:false`:

| Model | Resolution | 5 s | 10 s | Notes |
|---|---|---|---|---|
| `seedance_2_5` (default) | 720p | 35 | 70 | 1080p 5 s = 80 |
| `seedance_2_5_flash` | 720p | 25 | 50 | 480p/720p only, 4–30 s |
| `kling3_0_turbo` | 720p | 7.5 | 15 | 3–15 s, `start_image` only |
| `grok_video_v15_lite` | 720p | 5 | 10 | 1–15 s, `start_image` |

- Plan claim "Seedance 2.5 35 credits/5 s 720p": **VERIFIED**.
- Plan claim "Kling 3.0 ~7–10/5 s": **VERIFIED** for `kling3_0_turbo` (7.5). Plain `kling3_0` was not quoted.
- Credits are fractional (`credits_exact`). Store them as numbers, not integers.
- Under the 120-credit cap per Short, a Short gets 3 × 5 s `seedance_2_5` Shots (105), or about 16 × 5 s `kling3_0_turbo` Shots.

Still (hero frame) cost, from live `estimate_image_cost` at 9:16:

| Model | Credits | Status |
|---|---|---|
| `nano_banana_pro` | 2 | Plan claim "Nano Banana Pro 2/image": **VERIFIED** |
| `nano_banana_2_1` (1k) | 1.5 | Cheaper alternative |
| `auto` (maps to `gpt_image_2_6`) | 0.75 | Cheapest |

## 3. whisper.cpp 1.9.5

Sources: tag v1.9.5, `https://raw.githubusercontent.com/ggml-org/whisper.cpp/v1.9.5/examples/cli/cli.cpp` (cli.cpp), `.../v1.9.5/src/whisper.cpp` (whisper.cpp), `.../v1.9.5/README.md`. Arch package: `https://archlinux.org/packages/search/json/?q=whisper-cpp`.

| Claim | Status | Finding |
|---|---|---|
| Arch `whisper-cpp` is 1.9.5 | VERIFIED | `extra/whisper-cpp` 1.9.5-2 (updated 2026-11-21). It is **not installed** on this machine yet. |
| `-ojf` gives `transcription[].tokens[]` with `p` | VERIFIED | `-ojf`/`--output-json-full` (cli.cpp:189) sets `output_jsn_full`. `output_json` (cli.cpp:624ff) writes each token as `text`, `timestamps`/`offsets` (only when t0/t1 > -1), `id`, `p`, `t_dtw` (cli.cpp ~785–793). From 1.9.5, adjacent tokens that together form one UTF-8 character are merged, and the merged token keeps the first token's `p`. `-ojf` also turns on token timestamps (cli.cpp:1241). |
| `-ml 1 -sow` gives word segments | VERIFIED, with a caveat | `-ml`/`--max-len` (cli.cpp:165) and `-sow`/`--split-on-word` (cli.cpp:179) both exist; the README documents `-ml 1` as experimental word-level timestamps. **Without `-sow`, `-ml 1` splits at every BPE token**, which can be part of a word (whisper.cpp:6206–6207). `-sow` is required. |
| `-ml 1` keeps token `p`? (was untested) | VERIFIED: yes, by code reading only | `whisper_wrap_segment` (whisper.cpp:6238) splits inside the library and moves the original `whisper_token_data` structs, including `p`, into the new segments. The JSON reads them through `whisper_full_get_token_data` (whisper.cpp:8253). Special and timestamp tokens (`id >= eot`) stay in the token arrays with a `p`. Filter them out before taking word p = min token p. Confirm with one real run. |
| `--prompt` ≤224 tokens, soft bias | CHANGED: **223 usable tokens** | `max_prompt_ctx = min(n_max_text_ctx, n_text_ctx/2)` = 224 (whisper.cpp:7101), and one slot goes to the `prev` marker (`max_prompt_ctx - n_take0 - 1`, whisper.cpp:7301). When the prompt is too long, the **last** tokens are kept and the start is dropped silently. The prompt is only used while the decode temperature is below 0.5 (whisper.cpp:7285, :151), so it is dropped on high-temperature fallback retries. Pair it with `-nf`. |
| `--carry-initial-prompt` | VERIFIED: exists | cli.cpp:200, help text "always prepend initial prompt". The initial prompt is put back in front of **every** 30 s window, capped at max_prompt_ctx-1, with a warning when it is too long (whisper.cpp:7120–7130, 7286–7302). Without the flag, later windows push the prompt out. For 35–50 s Shorts there are only 1–2 windows, but use it anyway. |
| `-nf` | VERIFIED | `-nf`/`--no-fallback` (cli.cpp:180): "do not use temperature fallback while decoding". |
| `--dtw` presets | VERIFIED | `-dtw`/`--dtw` (cli.cpp:204). Accepted presets: `tiny`, `tiny.en`, `base`, `base.en`, `small`, `small.en`, `medium`, `medium.en`, `large.v1`, `large.v2`, `large.v3`, `large.v3.turbo` (cli.cpp:1072–1083). Other values give "unknown DTW preset". For the large-v3-turbo model, use `--dtw large.v3.turbo`. |

## 4. Remotion

| Claim | Status | Finding | Source |
|---|---|---|---|
| `npx create-video@latest` (TypeScript) | VERIFIED, flags added | Plain `npx create-video@latest` starts a wizard that asks for the package manager, template and Agent Skills. For a non-interactive run: `npx create-video@latest --yes --blank <dir>`. Other templates: `--hello-world`, `--render-server`. No TS/JS flag is documented; the templates are TypeScript. Requires Node 16+ (Node v26 is installed). | https://www.remotion.dev/docs/ ("Creating a new project") |
| `npx remotion render <entry> <comp> <out> --props` | VERIFIED | Syntax: `npx remotion render <entry-point\|serve-url>? <composition-id> <output-location>`. The entry point can be omitted: Remotion then uses `Config.setEntryPoint()`, or else `src/index.ts(x)` and the other default locations. If the composition ID is missing and there is no TTY or `CI` is set, the render fails, so always pass it. `--props` takes a JSON string or **a path to a JSON file**; use a file. | https://www.remotion.dev/docs/cli/render, https://www.remotion.dev/docs/terminology/entry-point |
| Free for a solo founder; re-check if hiring | VERIFIED | The free licence covers individuals, for-profit organisations with **up to 3 employees**, non-profits, and evaluation. Commercial use is allowed. Not allowed: selling or sublicensing a derivative of Remotion itself. A Company Licence is needed above 3 people: Creators $25/month per seat, Automators $0.01 per render with a $100/month minimum, Enterprise from $500/month. **Pending Remotion 5.0 change** (open PR #3750): the cap becomes "team of up to 3 people", contractors count, and terms move to remotion.pro/terms. A solo founder is free under both versions. | https://www.remotion.dev/license, https://github.com/remotion-dev/remotion/blob/main/LICENSE.md, https://github.com/remotion-dev/remotion/pull/3750 |

## 5. YouTube Data API v3

I re-fetched the key quotes for this section myself on 2026-12-05: `determine_quota_cost`, `revision_history` and `docs/videos`.

| Claim | Status | Finding | Source |
|---|---|---|---|
| `videos.insert` with `privacyStatus:"private"` + `publishAt` | VERIFIED | `status.publishAt` is ISO 8601 and "can be set only if the video's privacy status is private and the video has never been published". `videos.update` must also send `privacyStatus:"private"`. A time in the past publishes immediately. **If `privacyStatus` is omitted, the upload defaults to public**, so always send it. | https://developers.google.com/youtube/v3/docs/videos (status.publishAt, status.privacyStatus) |
| (Implicit) An unverified API project is forced to private uploads | CHANGED: lifted | Revision history, **2 Nov 2026**: uploads from unverified projects "are no longer restricted to private viewing mode. This change reverses the policy announced on July 28, 2020". Some uploads may still default to private because of creator account settings. No audit is needed for this pipeline. | https://developers.google.com/youtube/v3/revision_history |
| AI-disclosure field `status.containsSyntheticMedia` | VERIFIED | A boolean on `status`, settable in `videos.insert`/`videos.update`, that discloses realistic Altered or Synthetic content. It is echoed in write responses and **not returned by `videos.list`**, so it cannot be read back to check it. Added in the 30 Oct 2024 revision. | https://developers.google.com/youtube/v3/docs/videos, revision_history |
| `videos.insert` costs about 1600 (or 100) units | CHANGED | **1 unit**, from its own bucket with a **default of 100 calls/day**. History: about 1600 → about 100 (4 Dec 2025) → own bucket (1 Jun 2026). | https://developers.google.com/youtube/v3/determine_quota_cost, https://developers.google.com/youtube/v3/docs/videos/insert |
| `search.list` costs 100 units | CHANGED | **1 unit**, from its own bucket with a **default of 100 calls/day**. The plan's "100 calls/day bucket" is correct. | determine_quota_cost |
| `playlistItems.list`, `videos.list` | VERIFIED | 1 unit each, from the shared 10,000 units/day. `captions.insert` costs 400 (shared). Quotas reset at midnight Pacific Time. | determine_quota_cost |
| Uploads playlist = `UU` + channel ID without the leading `UC` | UNVERIFIABLE as an official contract | This pattern is not documented anywhere official. The documented way: `channels.list?part=contentDetails` → `contentDetails.relatedPlaylists.uploads` (1 unit). Fetch it once per competitor and cache it, instead of deriving the ID. | https://developers.google.com/youtube/v3/docs/channels |

## 6. Kokoro TTS (Kokoro-82M)

Sources: `https://raw.githubusercontent.com/hexgrad/kokoro/main/{README.md,pyproject.toml,LICENSE,kokoro/__main__.py}`, `https://pypi.org/pypi/kokoro/json`, `https://huggingface.co/hexgrad/Kokoro-82M/raw/main/README.md`, `https://huggingface.co/hexgrad/Kokoro-82M/raw/main/VOICES.md`.

| Claim | Status | Finding |
|---|---|---|
| pip package | VERIFIED | `kokoro` 0.9.4. The README installs with `pip install -q kokoro>=0.9.4 soundfile`. Dependencies: `huggingface_hub`, `loguru`, `misaki[en]>=0.9.4`, `numpy`, `torch`, `transformers`. |
| Python version | CHANGED (new constraint) | The PyPI 0.9.4 release requires **`>=3.10,<3.13`**; GitHub main says `<3.14`. pip enforces the PyPI value, so create the venv with Python 3.12 (`uv venv -p 3.12`). |
| System dependency | VERIFIED | `espeak-ng` is used for English out-of-dictionary fallback (README; VOICES.md lists the espeak fallback as `en-us`/`en-gb`). Arch package: `espeak-ng`. |
| Python usage | VERIFIED | `KPipeline(lang_code='a')`; `for gs, ps, audio in pipeline(text, voice='af_heart')`; write the audio at **24000 Hz**. |
| CLI | VERIFIED | Console script `kokoro`, or `python -m kokoro`. Options: `-m/--voice` (default `af_heart`), `-l/--language`, `-o/--output-file` (required, WAV 24 kHz), `-i/--input-file` or stdin, `-t/--text`, `-s/--speed` (default 1.0), `--debug`. |
| Licence Apache-2.0 | VERIFIED | The code is Apache-2.0 (LICENSE file), and the weights are Apache-2.0 (model card `license: apache-2.0`). |

English voice IDs with VOICES.md overall grades:

- American English (`a`), female: `af_heart` A, `af_bella` A-, `af_nicole` B-, `af_aoede` C+, `af_kore` C+, `af_sarah` C+, `af_alloy` C, `af_nova` C, `af_sky` C-, `af_jessica` D, `af_river` D.
- American English (`a`), male: `am_fenrir` C+, `am_michael` C+, `am_puck` C+, `am_echo` D, `am_eric` D, `am_liam` D, `am_onyx` D, `am_santa` D-, `am_adam` F+.
- British English (`b`), female: `bf_emma` B-, `bf_isabella` C, `bf_alice` D, `bf_lily` D.
- British English (`b`), male: `bm_fable` C, `bm_george` C, `bm_daniel` D, `bm_lewis` D+.

Defaults: `af_heart` has the best quality. The best-graded male voices are `am_michael` and `am_fenrir`. VOICES.md advises chunks of 100–200 tokens.

## Changes the spec and plan should pick up

1. whisper.cpp prompt limit: **223 tokens**, not 224. The start of a long prompt is cut silently. Use `-sow` with `-ml 1` (required), and add `--carry-initial-prompt -nf`. Filter special tokens (`id >= eot`) out of the word list.
2. Kokoro venv: Python **3.10–3.12** (PyPI 0.9.4 is `<3.13`).
3. Higgsfield: costs can be fractional (7.5). Prefer `kling3_0_turbo` or `grok_video_v15_lite` for cheap B-roll; seedance_2_5 at 1080p costs 80 per 5 s. Capture the `jobs_wait` completed-job shape on the first real run.
4. YouTube: `videos.insert` and `search.list` cost 1 unit each, from separate buckets of 100 calls/day. The private-only rule for unverified projects was lifted on 2026-11-02. Always send `privacyStatus` (the default is public). `containsSyntheticMedia` cannot be read back through `videos.list`. Get the uploads playlist from `channels.list` and don't derive it from `UU`.
5. Remotion: use `create-video --yes --blank` and `--props <file.json>`, and always pass the composition ID. The licence stays free while the team is ≤3 people.
6. vidIQ: the voiceover Script must not contain `[bracketed]` words, because they are taken as audio tags. Use `contentType:"short"` with `vidiq_outliers` for Shorts baselines.
