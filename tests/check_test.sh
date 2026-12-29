#!/usr/bin/env bash
# check.py (caption checks: Voiceover transcribed by whisper.cpp or faster-whisper, compared with the Script) against a
# throwaway Vault, DB and media folder, a fake whisper-cli and a stub faster_whisper module run by the real lib/fw_words.py.
# reconcile.py runs too: it shows the Hold and releases it.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL: $*"; exit 1; }
export VAULT=$t/vault SV_STATE_DIR=$t/state SV_MEDIA_DIR=$t/media SV_TODAY=2026-03-09 SV_NOTIFY=$t/notify \
  SV_WHISPER=$t/bin/whisper-cli SV_WHISPER_MODEL=$t/model.bin SV_FASTER_WHISPER=$t/bin/fw-python
mkdir -p "$t/bin" "$t/fw/faster_whisper" "$VAULT/VideoQueue/approved"; touch "$t/model.bin"
printf '#!/bin/sh\n' > "$t/notify"; chmod +x "$t/notify"
q=$VAULT/VideoQueue
sql() { sqlite3 "$SV_STATE_DIR/opportunities.db" "$1"; }

# Fake Voiceover audio: one heard word per line, "word p"; word i is said from 0.5*i s to 0.5*i+0.4 s.
# fake whisper-cli: logs its args, writes the -ojf JSON for -f to <-of>.json, one segment per word (-ml 1 -sow), each
# with timestamp tokens around the word's own tokens: special tokens (id >= eot) with p 0.01 that must not count
cat > "$t/bin/whisper-cli" <<EOF
#!/usr/bin/env python3
import json, os, sys
a = sys.argv[1:]
open("$t/whisper.args", "w").write("\n".join(a) + "\n")
open("$t/whisper.calls", "a").write("x")
if os.path.exists("$t/fail-whisper"): sys.exit(3)
seg = []
for i, line in enumerate(open(a[a.index("-f") + 1]).read().split("\n")):
    if not line: continue
    w, p = line.split()
    t0, t1 = 50 * i, 50 * i + 40  # whisper.cpp keeps times in 10 ms units; offsets are ms
    # two text tokens per word, the second sure (p 0.99); id 50256 is a text token in a multilingual model (eot 50257)
    tok = {"text": " " + w[:1], "id": 50256 if i == 0 else 1000 + i, "p": float(p), "t_dtw": -1}
    rest = {"text": w[1:], "id": 2000 + i, "p": 0.99, "t_dtw": -1}
    if not os.path.exists("$t/bad-whisper"):
        tok["offsets"] = {"from": t0 * 10, "to": t1 * 10}
    else:
        del tok["p"]
    spec = {"text": "[_TT_%d]" % t1, "id": 50365 + t1, "p": 0.01, "t_dtw": -1}
    seg.append({"timestamps": {"from": "x", "to": "y"}, "offsets": {"from": t0 * 10, "to": t1 * 10}, "text": " " + w,
                "tokens": [dict(spec, text="[_BEG_]", id=50365), tok, rest, spec]})
out = {"model": {"type": "large", "multilingual": True, "vocab": 51866}, "result": {"language": "en"}, "transcription": seg}
json.dump(out, open(a[a.index("-of") + 1] + ".json", "w"))
EOF
# stub faster_whisper: the real lib/fw_words.py imports it; logs the model and transcribe() keyword arguments
cat > "$t/fw/faster_whisper/__init__.py" <<EOF
import json, os, types
class WhisperModel:
    def __init__(self, model, **kw):
        open("$t/fw.log", "a").write(json.dumps({"model": model, **kw}) + "\n")
    def transcribe(self, audio, **kw):
        open("$t/fw.log", "a").write(json.dumps(kw) + "\n")
        if os.path.exists("$t/empty-fw"): return iter([]), None
        words = [types.SimpleNamespace(word=" " + l.split()[0], start=round(0.5 * i, 2), end=round(0.5 * i + 0.4, 2),
                                       probability=float(l.split()[1])) for i, l in enumerate(open(audio).read().split("\n")) if l]
        return iter([types.SimpleNamespace(words=words[:3]), types.SimpleNamespace(words=words[3:])]), None
EOF
printf '#!/bin/sh\nPYTHONPATH=%s exec python3 "$@"\n' "$t/fw" > "$t/bin/fw-python"
chmod +x "$t/bin/whisper-cli" "$t/bin/fw-python"
(cd "$repo" && python3 -c 'import sys; sys.path.insert(0, "lib"); import svdb; svdb.connect()')

narration='Version 2.1 of the MCP file server stops handing tokens to every client that connects.'
# video <slug> <narration> <people JSON> <terms JSON>: a producing Video with its Script, Voiceover and file in approved/
video() {
  sql "INSERT INTO videos (slug, state, folder) VALUES ('$1', 'producing', 'approved');
       INSERT INTO scripts (slug, script) VALUES ('$1', json_object('hook', '${HOOK-}', 'narration', '$2', 'claims', json('[]'),
         'people', json('$3'), 'terms', json('$4')));
       INSERT INTO voiceovers (slug, provider, voice, file) VALUES ('$1', 'kokoro', 'af_heart', '$SV_MEDIA_DIR/$1/narration.wav')"
  printf -- '---\ntitle: %s\nstate: producing\n---\n# %s\n' "$1" "$1" > "$q/approved/$1.md"
}
# say <slug> [p]: its Voiceover says the hook (HOOK, default none) and narration word for word, every word heard with p (default 0.95); stdin edits the lines
say() { mkdir -p "$SV_MEDIA_DIR/$1"; sql "SELECT trim(json_extract(script, '$.hook') || ' ' || json_extract(script, '$.narration')) FROM scripts WHERE slug = '$1'" \
  | tr ' ' '\n' | sed "s/\$/ ${2:-0.95}/" > "$SV_MEDIA_DIR/$1/narration.wav"; }
run() { (cd "$repo" && bin/check.py) 2> "$t/err" || { cat "$t/err"; fail "check.py exited non-zero"; }; }
reconcile() { (cd "$repo" && bin/reconcile.py) 2>/dev/null; }
state() { sql "SELECT state FROM videos WHERE slug = '$1'"; }
hold() { sql "SELECT hold FROM videos WHERE slug = '$1'"; }
att() { sql "SELECT message FROM attention WHERE slug = 'CHECKS-$1' AND resolved_at IS NULL"; }
calls() { cat "$t/whisper.calls" 2>/dev/null | wc -c; }

# --- 1. a Voiceover that says the Script is checked; whisper.cpp's word list is stored; special tokens don't count
video ok "$narration" '[]' '["MCP","file server"]'; say ok
run
[ "$(state ok)" = checked ] || fail "matching Voiceover not checked: $(state ok) $(hold ok)"
w=$SV_MEDIA_DIR/ok/words.json
[ "$(jq length "$w")" = 15 ] || fail "words.json does not hold 15 words: $(cat "$w")"
[ "$(jq -c '.[1]' "$w")" = '{"word":"2.1","start":0.5,"end":0.9,"p":0.95}' ] || fail "word shape wrong: $(jq -c '.[1]' "$w")"
[ "$(sql "SELECT transcriber FROM checks WHERE slug = 'ok'")" = whisper.cpp ] || fail "transcriber not recorded"
for f in -ojf -sow --carry-initial-prompt -nf; do grep -qx -- "$f" "$t/whisper.args" || fail "whisper-cli lacks $f"; done
grep -A1 -x -- -ml "$t/whisper.args" | tail -1 | grep -qx 1 || fail "whisper-cli lacks -ml 1"
grep -A1 -x -- --prompt "$t/whisper.args" | tail -1 | grep -qx 'MCP, file server' || fail "prompt is not the Script's terms"
ls "$SV_MEDIA_DIR/ok" | grep -qv -e '^words.json$' -e '^narration.wav$' && fail "whisper's raw JSON left behind: $(ls "$SV_MEDIA_DIR/ok")"
run; [ "$(calls)" = 1 ] || fail "a checked Video was transcribed again"

# --- 2. a Voiceover that differs from the Script is Held, naming the differing words
video differ "$narration" '[]' '[]'; say differ
sed -i -e 's/^tokens /tokins /' -e '/^every /d' "$SV_MEDIA_DIR/differ/narration.wav"; echo 'again 0.95' >> "$SV_MEDIA_DIR/differ/narration.wav"
run
[ "$(state differ)" = flagged ] || fail "differing Voiceover not Held: $(state differ)"
h=$(hold differ)
grep -qF "'tokens' heard as 'tokins'" <<< "$h" || fail "hold does not name the misheard word: $h"
grep -qF "'every' not heard" <<< "$h" || fail "hold does not name the missing word: $h"
grep -qF "'again' heard, not in the Script" <<< "$h" || fail "hold does not name the extra word: $h"
grep -qi flagged <<< "$h" && fail "Founder-facing hold says flagged: $h"
reconcile
[ -f "$q/flagged/differ.md" ] || fail "Held Video not moved to flagged/"
grep -qF "differ]]: Voiceover Held before Gate 2" "$VAULT/Feeds/2026-03-09.md" || fail "hold not in Attention"
grep -qF "approved/ to confirm these words and names as heard, or to rejected/" <<< "$h" || fail "hold does not say the Founder's way on: $h"
# the hook is said first (#44): a Voiceover with it is checked, one without it is Held naming it
HOOK='Leaked tokens.' video hooked "$narration" '[]' '[]'; say hooked
HOOK='Leaked tokens.' video hookless "$narration" '[]' '[]'; say hookless; sed -i '1,2d' "$SV_MEDIA_DIR/hookless/narration.wav"
run
[ "$(state hooked)" = checked ] || fail "Voiceover saying the hook and narration not checked: $(state hooked) $(hold hooked)"
[ "$(state hookless)" = flagged ] || fail "Voiceover without the hook not Held: $(state hookless)"
grep -qF "'leaked tokens' not heard" <<< "$(hold hookless)" || fail "hold does not name the missing hook: $(hold hookless)"

# --- 3. low-confidence words and the Script's people are Held for the Founder
video names 'Ada Lovelace says the MCP server leaks tokens.' '["Ada Lovelace"]' '["MCP"]'; say names
sed -i 's/^MCP 0.95$/MCP 0.1/' "$SV_MEDIA_DIR/names/narration.wav"
run
[ "$(state names)" = flagged ] || fail "low-p word and a person not Held: $(state names)"
grep -qF "MCP (0.1)" <<< "$(hold names)" || fail "hold does not name the low-confidence word: $(hold names)"
grep -qF "Ada Lovelace" <<< "$(hold names)" || fail "hold does not name the person: $(hold names)"
grep -q "differs" <<< "$(hold names)" && fail "a matching Voiceover reported as differing: $(hold names)"
video person 'Ada Lovelace says hi.' '["Ada Lovelace"]' '[]'; say person; run
[ "$(state person)" = flagged ] || fail "a named person alone not Held"
video lowp 'MCP leaks.' '[]' '[]'; say lowp 0.15; run
# a spoken number matches its digits either way round ("two point one" = 2.1); a different number still differs
video nums 'Version 2.1 ships 24 fixes, not twenty five, for 1,000 users, 105 days, error 4 0 4, build 3.5.' '[]' '[]'
mkdir -p "$SV_MEDIA_DIR/nums" "$SV_MEDIA_DIR/numdiff"
printf '%s 0.95\n' Version two point one ships twenty-four fixes, not 25, for one thousand users, one hundred and five days, error four zero four, build 3 .5. > "$SV_MEDIA_DIR/nums/narration.wav"  # faster-whisper splits 3.5 as '3' '.5'
video numdiff 'Version 2.1 ships.' '[]' '[]'
printf '%s 0.95\n' Version two point two ships. > "$SV_MEDIA_DIR/numdiff/narration.wav"
run
[ "$(state nums)" = checked ] || fail "spoken numbers reported as differing: $(hold nums)"
grep -qF "'2.1' heard as '2.2'" <<< "$(hold numdiff)" || fail "a different spoken number not Held: $(state numdiff) $(hold numdiff)"
[ "$(state lowp)" = checked ] || fail "a word at exactly min_p Held: $(hold lowp)"

# --- 4. without whisper.cpp, faster-whisper writes the same word list
video fw "$narration" '[]' '["MCP","file server"]'; say fw
SV_WHISPER=$t/none run
[ "$(state fw)" = checked ] || fail "faster-whisper Voiceover not checked: $(state fw) $(hold fw)"
cmp -s "$SV_MEDIA_DIR/fw/words.json" "$SV_MEDIA_DIR/ok/words.json" || fail "faster-whisper word list differs: $(cat "$SV_MEDIA_DIR/fw/words.json")"
[ "$(sql "SELECT transcriber FROM checks WHERE slug = 'fw'")" = faster-whisper ] || fail "faster-whisper not recorded"
tail -1 "$t/fw.log" | jq -e '.language == "en" and .word_timestamps == true and .initial_prompt == "MCP, file server"
  and .hotwords == "MCP, file server"' >/dev/null || fail "faster-whisper not asked for words with the terms: $(tail -1 "$t/fw.log")"
video nomodel "$narration" '[]' '[]'; say nomodel
SV_WHISPER_MODEL=$t/none run
[ "$(sql "SELECT transcriber FROM checks WHERE slug = 'nomodel'")" = faster-whisper ] || fail "whisper.cpp used without its model"

# --- 5. a failing or malformed whisper.cpp falls through to faster-whisper
video wfail "$narration" '[]' '[]'; say wfail
touch "$t/fail-whisper"; run; rm "$t/fail-whisper"
[ "$(sql "SELECT transcriber FROM checks WHERE slug = 'wfail'")" = faster-whisper ] || fail "failed whisper.cpp not followed by faster-whisper"
video wbad "$narration" '[]' '[]'; say wbad
touch "$t/bad-whisper"; run; rm "$t/bad-whisper"
[ "$(sql "SELECT transcriber FROM checks WHERE slug = 'wbad'")" = faster-whisper ] || fail "whisper.cpp words without p accepted"

# --- 6. with no transcriber the Video stays before Gate 2, in Attention, until one is there
video none "$narration" '[]' '[]'; say none
SV_WHISPER=$t/none SV_FASTER_WHISPER=$t/none run
[ "$(state none)" = producing ] || fail "unchecked Video moved on: $(state none)"
grep -q "no transcriber" <<< "$(att none)" || fail "no Attention without a transcriber: $(att none)"
[ -e "$SV_MEDIA_DIR/none/words.json" ] && fail "words.json written without a transcriber"
SV_WHISPER=$t/none SV_FASTER_WHISPER=$t/none run
[ "$(sql "SELECT count(*) FROM attention WHERE slug = 'CHECKS-none'")" = 1 ] || fail "Attention repeated each run"
reconcile; [ -n "$(att none)" ] || fail "reconcile resolved the checks Attention"
touch "$t/empty-fw"; SV_WHISPER=$t/none run; rm "$t/empty-fw"
[ "$(state none)" = producing ] || fail "an empty word list passed the checks: $(state none)"
run
[ "$(state none)" = checked ] && [ -z "$(att none)" ] || fail "checks did not run once a transcriber was there: $(state none) $(att none)"
video gone "$narration" '[]' '[]'; say gone
SV_WHISPER=$t/none SV_FASTER_WHISPER=$t/none run
sql "UPDATE videos SET state = 'rejected' WHERE slug = 'gone'"; SV_WHISPER=$t/none SV_FASTER_WHISPER=$t/none run
[ -z "$(att gone)" ] || fail "checks Attention kept for a Video no longer in production"

# --- 7. the prompt keeps whole terms, at most 223 bytes (whisper.cpp drops the start of a longer one)
long=$(python3 -c 'import json; print(json.dumps(["MCP"] + ["term%03d-%s" % (i, "x" * 20) for i in range(20)]))')
video long "$narration" '[]' "$long"; say long; run
p=$(grep -A1 -x -- --prompt "$t/whisper.args" | tail -1)
[ "${#p}" -le 223 ] && [ "${#p}" -gt 190 ] || fail "prompt not capped near 223 bytes: ${#p}"
[[ "$p" == "MCP, term000-"* && "$p" == *x ]] || fail "prompt not whole terms from the first: $p"

# --- 8. a Video that breaks the checks stays before Gate 2, in Attention, and doesn't stop the others
sql "INSERT INTO videos (slug, state) VALUES ('broken', 'producing'); INSERT INTO scripts (slug, script) VALUES ('broken', '{}');
     INSERT INTO voiceovers (slug, provider, voice, file) VALUES ('broken', 'kokoro', 'af_heart', '$SV_MEDIA_DIR/ok/narration.wav')"
SV_WHISPER=$t/none SV_FASTER_WHISPER=$t/none run; grep -q "no transcriber" <<< "$(att broken)" || fail "no transcriber not in Attention"
video after "$narration" '[]' '[]'; say after; run
[ "$(sql "SELECT count(*) FROM attention WHERE slug = 'CHECKS-broken'")" = 1 ] || fail "checks Attention not one item kept current"
[ "$(state broken)" = producing ] && grep -q "caption checks failed" <<< "$(att broken)" || fail "broken Video not in Attention: $(att broken)"
[ "$(state after)" = checked ] || fail "a broken Video stopped the others"

# --- 9. a Held Video moved to approved/ is checked (the Founder confirmed the words); to rejected/, rejected
mv "$q/flagged/differ.md" "$q/approved/"; reconcile
[ "$(state differ)" = checked ] && [ -z "$(hold differ)" ] || fail "Held Video approved not checked: $(state differ)"
reconcile; mkdir -p "$q/rejected"; mv "$q/flagged/names.md" "$q/rejected/"; reconcile
[ "$(state names)" = rejected ] || fail "Held Video moved to rejected/ not rejected: $(state names)"
echo "check_test: ok"
