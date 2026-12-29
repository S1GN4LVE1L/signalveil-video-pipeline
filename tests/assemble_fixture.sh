# Sourced by assemble_test.sh and assemble_full_test.sh: a throwaway Vault, DB and media folder, real ffmpeg and Remotion,
# and checked Shorts to assemble. Skipped without ffmpeg (with the ass filter) or Remotion, except under CI, where that fails.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL: $*"; exit 1; }
need() { [ -n "${CI:-}" ] && fail "$1"; echo "$(basename "$0" .sh): skipped, $1"; exit 0; }
FF=${SV_FFMPEG:-/usr/bin/ffmpeg}
[[ "$("$FF" -hide_banner -filters 2>/dev/null)" == *" ass "* ]] || need "no ffmpeg with the ass filter at $FF"
[ -d "$repo/video/node_modules/@remotion/cli" ] || need "run npm ci in video/ first"
command -v npx > /dev/null || need "no npx"
export VAULT=$t/vault SV_STATE_DIR=$t/state SV_MEDIA_DIR=$t/media SV_TODAY=2026-03-09 SV_NOTIFY=$t/notify SV_FFMPEG=$FF
FP=$(dirname "$FF")/ffprobe
mkdir -p "$t/bin" "$VAULT/VideoQueue/approved"
printf '#!/bin/sh\n' > "$t/notify"; chmod +x "$t/notify"
q=$VAULT/VideoQueue
sql() { sqlite3 "$SV_STATE_DIR/opportunities.db" "$1"; }
ff() { "$FF" -v error -y "$@"; }
(cd "$repo" && python3 -c 'import sys; sys.path.insert(0, "lib"); import svdb; svdb.connect()')

narration='Version 2.1 of the MCP file server stops handing tokens to every client — update now.'
spoken='An MCP server leaked every token. '"$narration"
# video <slug> <seconds> [narration]: a checked Short. Its Voiceover is a 24 kHz tone; its words.json hears the narration
# evenly over it, "tokens" heard as "tokins" and "—" not heard. Shots: a 2 s hook animated (a 1280x720 25 fps Shot with
# sound), a 2 s stat card of Claim 1, a 1 s broll that fell back to a local card and a thumbnail plate (not in the runtime).
video() {
  local slug=$1 secs=$2 n=${3:-$narration} d=$SV_MEDIA_DIR/$1
  mkdir -p "$d"
  ff -f lavfi -i "sine=frequency=220:duration=$secs:sample_rate=24000" -ac 1 "$d/narration.wav"
  ff -f lavfi -i "testsrc2=s=1280x720:r=25:d=3" -f lavfi -i "sine=frequency=880:duration=3" -shortest -pix_fmt yuv420p "$d/shot-1.mp4"
  python3 - "$n" "$secs" > "$d/words.json" <<'EOF'
import json, sys
full = "An MCP server leaked every token. " + sys.argv[1]
heard = [w.replace("tokens", "tokins") for w in full.split() if w != "—"]
step = (float(sys.argv[2]) - 0.4) / len(heard)
print(json.dumps([{"word": w, "start": round(0.2 + i * step, 3), "end": round(0.2 + i * step + 0.8 * step, 3), "p": 0.9}
                  for i, w in enumerate(heard)]))
EOF
  local script
  script=$(jq -cn --arg n "$n" '{hook: "An MCP server leaked every token.", outline: ["The leak", "The fix"], narration: $n,
    people: [], terms: [], claims: [{claim: 1, source_url: "https://github.com/x/y", text: "Version 2.1 fixes the leak", source_tag: "github.com"}],
    shots: [{type: "hook", duration_s: 2, template_id: "hook_veil", slots: {motion: "Slow push-in"}},
            {type: "stat_card", duration_s: 2, template_id: "stat_card", slots: {claim: 1}},
            {type: "broll", duration_s: 1, template_id: "broll_data", slots: {color: "teal"}},
            {type: "thumbnail_plate", duration_s: 1, template_id: "thumbnail_visor", slots: {signal: "red"}}]}')
  sql "INSERT INTO videos (slug, state, folder) VALUES ('$slug', 'checked', 'approved');
       INSERT INTO scripts (slug, script) VALUES ('$slug', json('${script//\'/\'\'}'));
       INSERT INTO voiceovers (slug, provider, voice, file) VALUES ('$slug', 'kokoro', 'af_heart', '$d/narration.wav');
       INSERT INTO checks (slug, transcriber, words, differences, low_p, people) VALUES ('$slug', 'whisper.cpp', '$d/words.json', '[]', '[]', '[]');
       INSERT INTO shots (slug, n, renderer, clip_file, fallback) VALUES ('$slug', 1, 'higgsfield', '$d/shot-1.mp4', NULL),
         ('$slug', 2, 'local', NULL, NULL), ('$slug', 3, 'local', NULL, '3 attempts used, the last animation failed'),
         ('$slug', 4, 'higgsfield', NULL, NULL)"
  printf -- '---\ntitle: %s\nstate: checked\n---\n# %s\n' "$slug" "$slug" > "$q/approved/$slug.md"
}
run() { (cd "$repo" && bin/assemble.py) 2> "$t/err" || { cat "$t/err"; fail "assemble.py exited non-zero"; }; }
reconcile() { (cd "$repo" && bin/reconcile.py) 2>/dev/null; }
state() { sql "SELECT state FROM videos WHERE slug = '$1'"; }
hold() { sql "SELECT hold FROM videos WHERE slug = '$1'"; }
att() { sql "SELECT message FROM attention WHERE slug = 'ASSEMBLY-$1' AND resolved_at IS NULL"; }
# probe <file>: "width,height,vcodec,acodec,sample_rate,duration" measured here, not taken from the DB
probe() {
  local v a
  v=$("$FP" -v error -select_streams v:0 -show_entries stream=width,height,codec_name -of csv=p=0 "$1")
  a=$("$FP" -v error -select_streams a:0 -show_entries stream=codec_name,sample_rate -of csv=p=0 "$1")
  echo "$(awk -F, '{print $2","$3","$1}' <<< "$v"),$a,$("$FP" -v error -show_entries format=duration -of csv=p=0 "$1")"
}
lufs() { "$FF" -hide_banner -nostats -i "$1" -filter_complex ebur128 -f null - 2>&1 | grep -E '^ +I: ' | tail -1 | awk '{print $2}'; }
# expect_final <slug> <seconds>: final.mp4 is 1080x1920 H.264, AAC at 48 kHz, that long (±0.1 s), at -14 ±1 LUFS
expect_final() {
  local f=$SV_MEDIA_DIR/$1/final.mp4 got l
  [ -f "$f" ] || fail "$1: no final.mp4"
  got=$(probe "$f")
  [[ "$got" == 1080,1920,h264,aac,48000,* ]] || fail "$1: final.mp4 is $got (width,height,vcodec,acodec,rate,duration)"
  awk -v d="${got##*,}" -v want="$2" 'BEGIN { exit !(d > want - 0.1 && d < want + 0.1) }' || fail "$1: lasts ${got##*,} s, not $2"
  l=$(lufs "$f")
  awk -v l="$l" 'BEGIN { exit !(l >= -15 && l <= -13) }' || fail "$1: loudness $l LUFS, not -14 ±1"
}
