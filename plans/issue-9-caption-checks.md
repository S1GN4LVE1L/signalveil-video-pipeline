# Plan: #9 Caption checks: whisper.cpp with faster-whisper fallback

Issue: GitHub #9. Plan Phase 6 (`video-check.py`), vendor-contracts §3.

## Decisions
- **`bin/check.py`** takes each `producing` Video that has a Voiceover, transcribes it and writes one word list `[{word, start, end, p}]` to `$SV_MEDIA_DIR/<slug>/words.json`. No model call.
- **Transcribers, tried in order, first usable list wins:**
  - whisper.cpp: `whisper-cli -m <model> -f <audio> -l en -ojf -ml 1 -sow --carry-initial-prompt -nf -np --prompt <terms> -of <prefix>`. Each `transcription[]` segment is one word: text stripped, start/end from `offsets` (ms), p = lowest `p` of its tokens with `id < eot` (eot 50257 for a multilingual model, 50256 for `.en`, from the JSON's `model.multilingual`). Env `SV_WHISPER` (binary, default `whisper-cli` on PATH), `SV_WHISPER_MODEL`.
  - faster-whisper, in its own venv: `lib/fw_words.py` run by `SV_FASTER_WHISPER` (the venv's python) calls `WhisperModel(...).transcribe(audio, language="en", word_timestamps=True, initial_prompt=terms, hotwords=terms)`; p = `word.probability`. `SV_FW_MODEL` (default `large-v3-turbo`).
  - A transcriber counts as unavailable when its binary/model is missing, and as failed on a non-zero exit, timeout or a list of the wrong shape (missing p or offsets, no word, empty list): fail closed, try the next.
- **Prompt** = Script `terms` joined with ", ", whole terms only, at most 223 UTF-8 bytes (every token is at least one byte, so at most 223 tokens; a longer prompt would silently lose its start).
- **Checks** (`config/scoring.json` `checks.min_p`):
  - word diff of the Script's narration (what the Voiceover reads) against the heard words, both normalised (lower case, punctuation dropped), `SequenceMatcher(autojunk=False)`; each difference named (`'x' heard as 'y'`, `'x' not heard`, `'y' heard, not in the Script`);
  - heard words with p below `min_p`;
  - every name in the Script's `people` (spelling for the Founder to confirm).
- **State**: nothing found → `checked`. Anything found → `flagged` (Held) with the findings in `videos.hold`, which reconcile shows in Attention. A Held Video with a `checks` row moved to `approved/` goes to `checked` (the Founder confirmed the words and names); a Script Hold still goes back to `approved`. `rejected/` rejects either.
- **No transcriber** (or both fail): not Held, since approving that Hold would pass an unchecked Video. The Video stays `producing` (so it never reaches Gate 2) with Attention `CHECKS-<slug>`, tried again next run; reconcile leaves `CHECKS-` items alone; resolved once checks run or the Video leaves `producing`.
- **`sql/011_checks.sql`**: `checks(slug, transcriber, words, differences, low_p, people, created_at)`. `checked` is already in the state CHECK (010), so `videos` is not rebuilt.
- GLOSSARY "Held" now covers the checks Hold before Gate 2.

## Tests (`tests/check_test.sh`, real `bin/check.py` and `bin/reconcile.py`)
- Fake `whisper-cli` writes `-ojf` JSON (with special tokens) built from a word file; a stub `faster_whisper` module on `PYTHONPATH` runs the real `lib/fw_words.py`.
- Voiceover matching the Script → `checked`, words.json shape; a different word → Held naming it.
- Low-p word and a Script person → Held naming them; special tokens don't lower p.
- No whisper-cli → faster-whisper writes an identical words.json; the prompt carries the terms, capped.
- Neither → stays `producing`, `CHECKS-` Attention survives reconcile, no words.json; whisper-cli failing or bad shape falls through.
- Held at checks → approved/ → `checked`; Script Hold → approved/ still `approved`.

## Unverified
Neither transcriber has been run on this machine: the real `-ojf` shape at `-ml 1 -sow`, mp3 input, `min_p`'s default and the false-difference rate on numbers ("2.1" vs "two point one") need one real run.
