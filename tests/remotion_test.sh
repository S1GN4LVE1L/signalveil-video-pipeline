#!/usr/bin/env bash
# Each local Shot composition in video/ really renders from its fixture props at the theme's size and the Shot's length
# (spec story 28, issue #8). Needs `npm ci` in video/ (Remotion downloads its headless Chrome on the first render) and ffprobe;
# skipped, saying so, without them. The static theme checks that run everywhere are in shots_test.sh.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL: $*"; exit 1; }
cd "$repo/video"
for need in npx ffprobe; do command -v $need > /dev/null || { echo "remotion_test: skipped, no $need"; exit 0; }; done
[ -d node_modules/@remotion/cli ] || { echo "remotion_test: skipped, run npm ci in video/ first"; exit 0; }
w=$(jq .width theme.json) h=$(jq .height theme.json) fps=$(jq .fps theme.json)
for f in fixtures/*.json; do
  id=$(basename "$f" .json)
  npx remotion render src/index.ts "$id" "$t/$id.mp4" --props="$f" --log=error > "$t/log" 2>&1 || { cat "$t/log"; fail "$id did not render"; }
  got=$(ffprobe -v error -select_streams v:0 -count_frames -show_entries stream=width,height,nb_read_frames -of csv=p=0 "$t/$id.mp4")
  [ "$got" = "$w,$h,$(jq ".duration_s * $fps | round" "$f")" ] || fail "$id rendered as $got (width,height,frames), not ${w}x$h for its duration_s"
done
echo "remotion_test: ok ($(ls fixtures | wc -l) compositions)"
