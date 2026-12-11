# Plan: #10 Assembly: Remotion Short template with ffmpeg fallback

Issue: GitHub #10. Plan Phase 6 (assembly), spec stories 42–45.

## Decisions
- **`bin/assemble.py`** takes each `checked` Short (its Script, Voiceover, `words.json` from #9 and Shots from #8) and makes `$SV_MEDIA_DIR/<slug>/final.mp4`. Work files go to `$SV_MEDIA_DIR/<slug>/work/`. No model call.
- **ffmpeg**: `SV_FFMPEG` (absolute path to a build with libass, default `/usr/bin/ffmpeg`); ffprobe is the one beside it.
- **1. Normalise**: the Voiceover becomes 48 kHz stereo WAV. Each Higgsfield Shot becomes 1080×1920 (scaled to cover, then cropped), constant 30 fps, no audio, exactly its length (cut, or the last frame held). All of this goes into `work/public/` with the fonts, which is Remotion's `--public-dir` for this Video.
- **Timeline**: the intro bumper (`theme.json` `bumper_s`, wordmark `bumper_text`) comes first, then the Voiceover. The Shots run in Script order. Thumbnail plates are left out (not in the runtime). Each Shot's `duration_s` is scaled by one factor so that together they last exactly as long as the Voiceover, and Shot boundaries are rounded to frames. Video length = bumper + Voiceover.
- **Shot content** comes from the DB `shots` row, not the Script type:
  - a Higgsfield Shot with its animation is that animation;
  - a Higgsfield Shot that fell back (or has no animation) is a **fallback card**: a title card showing the Outline point being narrated when the Shot starts (`outline[floor(start / runtime × len(outline))]`; the hook text if the Script has no Outline);
  - stat_card and source_tag take the Claim's text and `source_tag` from the Script (set by code).
- **Captions** are spelled from the Script and timed by Whisper:
  - The narration is split on whitespace. A piece with no letters or digits (e.g. "—") is joined to the word before it.
  - The Script's normalised tokens are aligned with the heard tokens (`SequenceMatcher`, check.py's `norm`). A Script word takes the start and end of the heard words its tokens match.
  - A word with no match is spread evenly between its neighbours.
  - Pages hold up to 3 words, and a sentence end closes a page. The word being said is highlighted in the accent colour (Remotion only).
- **2. Render**:
  - Remotion composition `Short` (`video/src/Short.tsx`) from `work/props.json`: frames for the bumper, Shots and captions, and the narration file.
  - If Remotion fails (non-zero exit, timeout, no output), the **ffmpeg-only render** runs instead. Every segment is a theme-colour card (bumper, local Shots, fallback cards) or a normalised animation, joined with `concat`. Then `ass=captions.ass` burns in the captions and the card text (stat_card and source_tag cards keep "Source: <tag>"). The Voiceover is delayed by the bumper and muxed.
  - Script text only ever goes into `props.json` or `captions.ass`, never into a filter string. ffmpeg runs with cwd `work/`.
  - ASS text escapes `\` (followed by a word joiner), `{` and `}`. This was checked on this machine's libass, which also loads the woff2 fonts.
  - Env `SV_NPX` (default `npx`).
- **3. Loudness**: two-pass `loudnorm` (I −14, TP −1.5, LRA 11, `linear=true`). Pass 2 copies the video and re-encodes AAC at 48 kHz to a temporary file, which is renamed to `final.mp4`. A pass-1 measurement that can't be read counts as a failed render.
- **4. Checks** on `final.mp4` (`config/scoring.json` `assembly`):
  - size = theme width × height;
  - duration between `min_s` and `max_s` (35–50);
  - codecs h264 and aac;
  - integrated loudness (ffmpeg `ebur128`) within `lufs_tolerance` (1) of `lufs` (−14);
  - captions equal to the Script narration, read back from what the renderer was given (`props.json` captions, or `captions.ass` caption events).
- **State**:
  - All checks pass: `gate2_pending`.
  - Any check fails: Held (`flagged`), with the failed checks in `videos.hold`. Moving it to approved/ takes the render to Gate 2 as it is (`gate2_pending`); rejected/ rejects it. Reconcile's CASE checks `assemblies` first.
  - No render at all (Remotion and ffmpeg both fail): not Held. It stays `checked` with one `ASSEMBLY-<slug>` Attention item, kept current and retried next run. Reconcile leaves `ASSEMBLY-` items alone; they are resolved once the Video is assembled or leaves `checked`.
- **Gate 2 note**: the Video's file gets a `## Assembly` section showing the renderer (and why Remotion was not used), a link to `final.mp4` and each check's result. Reconcile moves the file to ready/ (or flagged/).
- **`sql/012_assembly.sql`**: `assemblies(slug, renderer, file, fallback, checks JSON, created_at)`. `gate2_pending` is already in the state CHECK (010), so `videos` is not rebuilt.
- `video/theme.json` gains `bumper_text`. `fixtures/Short.json` renders standalone (no narration or media) for remotion_test. GLOSSARY "Held" covers the assembly Hold.

## Tests
- `tests/assemble_test.sh` (mutation target; a few-second fixture under an `SV_SCORING` with a 3–10 s window), real ffmpeg and Remotion:
  - Remotion render probed in bash: size, codecs, 48 kHz, length, ebur128 LUFS within ±1; normalised Shot 1080×1920, 30 fps, silent.
  - Props: fallback card, Claim text and Source tag, no thumbnail plate, caption spelling from the Script.
  - Gate 2 note in ready/.
  - Forced Remotion failure (`SV_NPX=false`): the ffmpeg render, with captions burned in (the caption band of a frame at a caption time is not flat background; during the bumper it is).
  - A failed check Holds, Attention, approved/ → `gate2_pending`. Both renderers failing → stays `checked`, one Attention item, kept through reconcile.
- `tests/assemble_full_test.sh`: one Remotion render of a 36 s Voiceover under the real config → 1080×1920, 35–50 s, H.264/AAC, −14 ±1 LUFS, `gate2_pending`.
- No silent skip under `CI`: no ffmpeg with `ass`, or no Remotion, fails there.

## Unverified
Rendering with real Higgsfield output or a real Voiceover, and how the captions look on a phone. Only the fixtures have been rendered.
