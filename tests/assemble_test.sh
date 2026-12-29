#!/usr/bin/env bash
# assemble.py (checked Short -> final.mp4 -> Gate 2) with real ffmpeg and Remotion on a few-second fixture, under a
# config whose length window is 3-10 s (assemble_full_test.sh renders a real-length Short under the real config).
# reconcile.py runs too: it moves the file to ready/ or shows the Hold and releases it.
source "$(dirname "$0")/assemble_fixture.sh"
jq '.assembly.min_s = 3 | .assembly.max_s = 10' "$repo/config/scoring.json" > "$t/scoring.json"
export SV_SCORING=$t/scoring.json
# band <file> <seconds>: brightest luma in the caption band (y 1300-1620) of the frame at that time; flat background is ~20
band() { "$FF" -hide_banner -ss "$2" -i "$1" -frames:v 1 -vf "crop=1080:320:0:1300,signalstats,metadata=print:key=lavfi.signalstats.YMAX" \
  -f null - 2>&1 | grep -o 'YMAX=[0-9]*' | awk -F= 'NR == 1 {print $2}'; }
# a time in the stat card (local, plain background, 3.1-4.7 s) just after a caption word starts
in_card() { jq '[.[] | .start + 1.5 | select(. > 3.3 and . < 4.4)][0] + 0.05' "$SV_MEDIA_DIR/$1/words.json"; }

# --- 1. Remotion renders a checked Short: bumper + Voiceover long, 1080x1920, H.264/AAC 48 kHz, -14 LUFS; to Gate 2
video rem 4
run
[ "$(state rem)" = gate2_pending ] || fail "assembled Short not at Gate 2: $(state rem) $(hold rem) $(cat "$t/err")"
[ "$(sql "SELECT renderer FROM assemblies WHERE slug = 'rem'")" = remotion ] || fail "renderer not recorded as remotion"
expect_final rem 5.5
w=$SV_MEDIA_DIR/rem/work
# inputs normalised: the Shot to 1080x1920, constant 30 fps, silent, its scaled length (2 s x 4/5 = 48 frames); Voiceover 48 kHz
[ "$("$FP" -v error -count_frames -show_entries stream=codec_type,width,height,r_frame_rate,nb_read_frames -of csv=p=0 "$w/public/shot-1.mp4")" = "video,1080,1920,30/1,48" ] \
  || fail "Shot not normalised: $("$FP" -v error -show_entries stream=codec_type,width,height,r_frame_rate -of csv=p=0 "$w/public/shot-1.mp4")"
[ "$("$FP" -v error -show_entries stream=sample_rate -of csv=p=0 "$w/public/narration.wav")" = 48000 ] || fail "Voiceover not 48 kHz"
p=$w/props.json
[ "$(jq -c '[.shots[] | .component]' "$p")" = '["Clip","StatCard","TitleCard"]' ] || fail "Shots wrong: $(jq -c '.shots' "$p")"
[ "$(jq -c '.shots[1].props' "$p")" = '{"text":"Version 2.1 fixes the leak","source_tag":"github.com"}' ] || fail "stat card not the Claim and its Source tag"
[ "$(jq -r '.shots[2].props.title' "$p")" = "The fix" ] || fail "fallback card is not the Outline point narrated then: $(jq -c '.shots[2]' "$p")"
[ "$(jq -c '[.shots[] | .from, .frames]' "$p")" = '[0,48,48,48,96,24]' ] || fail "Shots not scaled to the Voiceover: $(jq -c '[.shots[] | .from, .frames]' "$p")"
[ "$(jq -c '[.duration_s, .bumper_frames]' "$p")" = '[5.5,45]' ] || fail "length is not bumper + Voiceover: $(jq -c '[.duration_s, .bumper_frames]' "$p")"
# captions: the Script's words, in order, on the heard timings ("tokens" spelled as written, timed as heard "tokins")
[ "$(jq -r '[.captions[].words[].text] | join(" ")' "$p")" = "$hook $narration" ] || fail "captions are not the hook and narration: $(jq -r '[.captions[].words[].text] | join(" ")' "$p")"
tf=$(jq '[.[] | select(.word == "tokins")][0].start * 30 | round' "$SV_MEDIA_DIR/rem/words.json")
[ "$(jq '[.captions[].words[] | select(.text == "tokens")][0].from' "$p")" = "$tf" ] || fail "caption not on Whisper's timing"
jq -e '[.captions[] | .words | length <= 3] | all' "$p" > /dev/null || fail "a caption page has more than 3 words"
jq -e '[.captions[].words[] | select(.text == "client —")] | length == 1' "$p" > /dev/null || fail "punctuation not joined to the word before"
reconcile
f=$q/ready/rem.md
[ -f "$f" ] || fail "Gate 2 file not in ready/: $(ls -R "$q")"
grep -qF "## Assembly" "$f" && grep -qF "Rendered by Remotion" "$f" && grep -qF "$SV_MEDIA_DIR/rem/final.mp4" "$f" || fail "Gate 2 note lacks the render: $(cat "$f")"
for c in "1080×1920: ok" "5.5 s, within 3–10 s: ok" "H.264/AAC: ok" "LUFS, within ±1 of -14: ok" "Captions match the Script: ok"; do
  grep -qF "$c" "$f" || fail "Gate 2 note lacks '$c': $(cat "$f")"
done
grep -q "Gate 2" <<< "$(grep -F rem "$VAULT/Feeds/2026-03-09.md")" || fail "not waiting for Gate 2 in Attention"
m=$(stat -c %Y "$SV_MEDIA_DIR/rem/final.mp4"); run
[ "$(stat -c %Y "$SV_MEDIA_DIR/rem/final.mp4")" = "$m" ] || fail "a Short at Gate 2 was assembled again"

# --- 2. a forced Remotion failure makes the ffmpeg render, captions burned in; braces and \N in the Script are shown as
# written (libass would hide an unescaped {...} and break the line at \N, and the captions would differ from the Script)
video fb 4 'Version 2.1 of the MCP server stops handing {scope} tokens to every client — \N update now.'
SV_NPX=false run
[ "$(state fb)" = gate2_pending ] || fail "ffmpeg render not at Gate 2: $(state fb) $(hold fb)"
[ "$(sql "SELECT renderer FROM assemblies WHERE slug = 'fb'")" = ffmpeg ] || fail "renderer not recorded as ffmpeg"
grep -q "Remotion" <<< "$(sql "SELECT fallback FROM assemblies WHERE slug = 'fb'")" || fail "why ffmpeg rendered it not recorded"
expect_final fb 5.5
fin=$SV_MEDIA_DIR/fb/final.mp4
[ "$(band "$fin" 0.7)" -lt 60 ] || fail "caption band not plain in the bumper ($(band "$fin" 0.7)): the measure is wrong"
[ "$(band "$fin" "$(in_card fb)")" -gt 150 ] || fail "no caption burned in at $(in_card fb) s (band YMAX $(band "$fin" "$(in_card fb)"))"
[ "$(band "$SV_MEDIA_DIR/rem/final.mp4" "$(in_card rem)")" -gt 150 ] || fail "no caption in the Remotion render at $(in_card rem) s"
grep -qF "Version 2.1 fixes the leak" "$SV_MEDIA_DIR/fb/work/captions.ass" && grep -qF "Source: github.com" "$SV_MEDIA_DIR/fb/work/captions.ass" \
  || fail "stat card text or its Source tag not in the ffmpeg render"
reconcile; grep -qF "Rendered by ffmpeg" "$q/ready/fb.md" || fail "Gate 2 note does not say ffmpeg rendered it"

# --- 3. a failed check Holds the Short; approved/ takes it to Gate 2 as it is (rejected/ is reconcile_test's)
video long 4
jq '.assembly.max_s = 5' "$t/scoring.json" > "$t/tight.json"
SV_NPX=false SV_SCORING=$t/tight.json run
[ "$(state long)" = flagged ] || fail "a Short over max_s not Held: $(state long)"
h=$(hold long)
grep -qF "5.5 s, outside 3–5 s" <<< "$h" || fail "hold does not name the failed check: $h"
grep -qF "approved/ to take it to Gate 2 as it is" <<< "$h" || fail "hold does not say the Founder's way on: $h"
grep -qF "Captions" <<< "$h" && fail "hold names a check that passed: $h"
grep -qi flagged <<< "$h" && fail "Founder-facing hold says flagged: $h"
reconcile
[ -f "$q/flagged/long.md" ] && grep -qF "5.5 s, outside 3–5 s: failed" "$q/flagged/long.md" || fail "Held Short not in flagged/ with its checks"
grep -qF "long]]: Short Held before Gate 2" "$VAULT/Feeds/2026-03-09.md" || fail "hold not in Attention"
[ "$(sql "SELECT count(*) FROM checks WHERE slug = 'long'")$(sql "SELECT count(*) FROM assemblies WHERE slug = 'long'")" = 11 ] \
  || fail "a Held render must have both a checks and an assemblies row here"
mv "$q/flagged/long.md" "$q/approved/"; reconcile
[ "$(state long)" = gate2_pending ] && [ -z "$(hold long)" ] || fail "Held Short approved not at Gate 2: $(state long)"
reconcile; [ -f "$q/ready/long.md" ] || fail "approved Held Short not in ready/"

# --- 4. a render of the wrong size or codecs is broken: not Held, it stays checked with Attention and no final.mp4;
# a loudness off target is Held (ffprobe and ebur128 made to report them)
mkdir "$t/bad"
printf '#!/bin/sh\n%s "$@" | sed -e "s/\\"width\\": 1080/\\"width\\": 720/" -e "s/\\"h264\\"/\\"hevc\\"/"\n' "$FP" > "$t/bad/ffprobe"
printf '#!/bin/sh\ncase "$*" in *ebur128*) %s "$@"; s=$?; echo "    I:         -20.0 LUFS" >&2; exit $s;; esac\nexec %s "$@"\n' "$FF" "$FF" > "$t/bad/ffmpeg"
mkdir "$t/q"; cp "$t/bad/ffmpeg" "$t/q/"; ln -s "$FP" "$t/q/ffprobe"  # q: loudness off target only
chmod +x "$t/bad/ffprobe" "$t/bad/ffmpeg" "$t/q/ffmpeg"
video bad 4
SV_NPX=false SV_FFMPEG=$t/bad/ffmpeg run
[ "$(state bad)" = checked ] && [ -z "$(hold bad)" ] || fail "a broken render not kept checked: $(state bad) $(hold bad)"
for c in "720×1920, not 1080×1920" "codecs hevc/aac, not H.264/AAC"; do
  grep -qF -- "$c" <<< "$(att bad)" || fail "Attention does not name '$c': $(att bad)"
done
[ -e "$SV_MEDIA_DIR/bad/final.mp4" ] && fail "a broken render left as final.mp4"
[ "$(sql "SELECT count(*) FROM assemblies WHERE slug = 'bad'")" = 0 ] || fail "a broken render recorded as assembled"
video quiet 4
SV_NPX=false SV_FFMPEG=$t/q/ffmpeg run
[ "$(state quiet)" = flagged ] && grep -qF -- "-20.0 LUFS, not within ±1 of -14" <<< "$(hold quiet)" || fail "loudness off target not Held: $(state quiet) $(hold quiet)"

# --- 5. no render at all: stays checked with one Attention item, kept through reconcile; a broken Video doesn't stop the others
printf '#!/bin/sh\ncase "$*" in *captions.ass*) exit 1;; esac\nexec %s "$@"\n' "$FF" > "$t/bin/ffmpeg"; chmod +x "$t/bin/ffmpeg"
ln -s "$FP" "$t/bin/ffprobe"
video none 4
SV_NPX=false SV_FFMPEG=$t/bin/ffmpeg run
[ "$(state none)" = checked ] || fail "unrendered Short moved on: $(state none)"
grep -q "neither Remotion nor ffmpeg" <<< "$(att none)" || fail "no Attention when nothing rendered: $(att none)"
[ -e "$SV_MEDIA_DIR/none/final.mp4" ] && fail "final.mp4 left without a render"
SV_NPX=false SV_FFMPEG=$t/bin/ffmpeg run
[ "$(sql "SELECT count(*) FROM attention WHERE slug = 'ASSEMBLY-none'")" = 1 ] || fail "Attention repeated each run"
reconcile; [ -n "$(att none)" ] || fail "reconcile resolved the assembly Attention"
sql "INSERT INTO videos (slug, state) VALUES ('broken', 'checked'); INSERT INTO scripts (slug, script) VALUES ('broken', '{}')"
SV_NPX=false run  # broken comes first (by slug)
grep -q "assembly failed" <<< "$(att broken)" || fail "broken Video not in Attention: $(att broken)"
[ "$(state none)" = gate2_pending ] && [ -z "$(att none)" ] || fail "not assembled once a renderer worked, or a broken Video stopped it: $(state none) $(att none)"
sql "UPDATE videos SET state = 'rejected' WHERE slug = 'broken'"; run
[ -z "$(att broken)" ] || fail "assembly Attention kept for a Video no longer checked"
echo "assemble_test: ok"
