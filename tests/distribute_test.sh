#!/usr/bin/env bash
# Gate 2 (gate2.py drafts the Packaging, reconcile.py checks the Founder's edits) and distribute.py (private scheduled
# YouTube upload) against a throwaway Vault, DB and media folder, a fake claude and a fake Google endpoint
# (tests/fake_youtube.py, started here: in the sandbox each command has its own network). youtube-auth.py at the end.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d)
fail() { echo "FAIL: $*"; exit 1; }
FF=${SV_FFMPEG:-/usr/bin/ffmpeg}
[ -x "$FF" ] || { [ -n "${CI:-}" ] && fail "no ffmpeg at $FF"; echo "distribute_test: skipped, no ffmpeg at $FF"; exit 0; }
export TZ=UTC CLAUDE=$t/claude VAULT=$t/vault SV_STATE_DIR=$t/state SV_MEDIA_DIR=$t/media SV_CONFIG_DIR=$t/cfg \
  SV_TODAY=2030-01-07 SV_NOTIFY=$t/notify SV_FFMPEG=$FF
mkdir -p "$t/srv" "$VAULT/VideoQueue/ready" "$VAULT/VideoQueue/approved"; mkdir -m 700 "$SV_CONFIG_DIR"
python3 "$repo/tests/fake_youtube.py" "$t/srv" & srv=$!
trap 'kill $srv 2>/dev/null; rm -rf "$t"' EXIT
for _ in $(seq 50); do [ -s "$t/srv/port" ] && break; sleep 0.1; done
port=$(cat "$t/srv/port")
export SV_OAUTH_BASE=http://127.0.0.1:$port SV_YOUTUBE_BASE=http://127.0.0.1:$port
printf '#!/bin/sh\n' > "$t/notify"; chmod +x "$t/notify"
q=$VAULT/VideoQueue log=$t/srv/http.log
touch "$log"
sql() { sqlite3 "$SV_STATE_DIR/opportunities.db" "$1"; }
state() { sql "SELECT state FROM videos WHERE slug = '$1'"; }
hold() { sql "SELECT hold FROM videos WHERE slug = '$1'"; }
att() { sql "SELECT message FROM attention WHERE slug = 'UPLOAD-$1' AND resolved_at IS NULL"; }
fm() { sed -n "s/^$2: //p" "$1"; }
gate2() { (cd "$repo" && bin/gate2.py) 2> "$t/err" || { cat "$t/err"; fail "gate2.py exited non-zero"; }; }
reconcile() { (cd "$repo" && bin/reconcile.py) 2>/dev/null; }
distribute() { (cd "$repo" && bin/distribute.py) 2> "$t/err"; }
# inserts <slug>: session starts sent for that Video (its title in the request body)
inserts() { jq -c --arg s "$1: " 'select(.method == "POST" and .query.uploadType == "resumable" and (.body | fromjson | .snippet.title | startswith($s)))' "$log" | wc -l; }
puts() { jq -c 'select(.method == "PUT" and .length > 0)' "$log" | wc -l; }  # requests sending bytes
(cd "$repo" && python3 -c 'import sys; sys.path.insert(0, "lib"); import svdb; svdb.connect()')

# fake claude: the title worker gets the Script between <script> tags; it replies $FAKE_TITLE (or {"title": "<slug> ..."})
cat > "$t/claude" <<EOF
#!/bin/sh
cat > "$t/stdin"; cp "$t/stdin" "$t/stdin.\$(date +%s%N)"
if [ -n "\${FAKE_TITLE:-}" ]; then printf '%s\n' "\$FAKE_TITLE"; exit 0; fi
slug=\$(grep -o 'hook": "[a-z0-9]*' "$t/stdin" | head -1 | cut -d'"' -f3)
printf '{"title": "%s: the MCP leak, fixed"}\n' "\$slug"
EOF
chmod +x "$t/claude"
calls() { ls "$t" | grep -c '^stdin\.' || true; }

# video <slug>: a gate2_pending Short (Script with 3 Claims, two citing one page; a 640x360 thumbnail plate Still;
# a 320x568 final.mp4), its file in ready/ as assemble.py left it
video() {
  local s=$1 d=$SV_MEDIA_DIR/$1
  mkdir -p "$d"
  "$FF" -v error -y -f lavfi -i "testsrc2=s=320x568:r=30:d=3" -f lavfi -i "sine=duration=3" -shortest -pix_fmt yuv420p "$d/final.mp4"
  "$FF" -v error -y -f lavfi -i "color=red:s=640x360" -frames:v 1 "$d/plate.png"
  local script
  script=$(jq -cn --arg s "$s" '{hook: $s, outline: ["The leak", "The fix"], narration: "Version 2.1 fixes the token leak.",
    people: [], terms: [], claims: [
      {claim: 1, source_url: "https://github.com/x/y/releases/tag/v2.1", text: "Version 2.1 fixes the leak", source_tag: "github.com"},
      {claim: 2, source_url: "https://example.com/advisory", text: "Tokens leaked", source_tag: "example.com"},
      {claim: 3, source_url: "https://github.com/x/y/releases/tag/v2.1", text: "Update now", source_tag: "github.com"}],
    shots: [{type: "stat_card", duration_s: 2, template_id: "stat_card", slots: {claim: 1}},
            {type: "thumbnail_plate", duration_s: 1, template_id: "thumbnail_visor", slots: {}}]}')
  sql "INSERT INTO opportunities (opp_id, record, first_seen, updated_at) VALUES ('o-$s', json('{\"working_title\": \"Working $s\"}'), '2030-01-01', '2030-01-01');
       INSERT INTO videos (slug, state, folder, opp_id) VALUES ('$s', 'gate2_pending', 'ready', 'o-$s');
       INSERT INTO scripts (slug, script) VALUES ('$s', json('$script'));
       INSERT INTO shots (slug, n, renderer, still_file) VALUES ('$s', 2, 'higgsfield', '$d/plate.png');
       INSERT INTO assemblies (slug, renderer, file, checks) VALUES ('$s', 'remotion', '$d/final.mp4', '[]')"
  printf -- '---\ntitle: "Working %s"\nopp_id: o-%s\nstate: gate2_pending\n---\n# Working %s\n\n## Assembly\nRendered by Remotion\n' "$s" "$s" "$s" > "$q/ready/$s.md"
}
dims() { "$(dirname "$FF")/ffprobe" -v error -show_entries stream=width,height,codec_name -of csv=p=0 "$1"; }

# --- 1. gate2.py drafts the Packaging: a schema-checked title from the Script only, the plate Still, the next Mon/Wed/Fri 17:00
video a
gate2
f=$q/ready/a.md
[ "$(fm "$f" title)" = '"a: the MCP leak, fixed"' ] || fail "drafted title not in the frontmatter: $(cat "$f")"
[ "$(fm "$f" thumbnail)" = thumbnail.jpg ] && [ -z "$(fm "$f" publish_at)" ] && grep -q '^publish_at:' "$f" && grep -qF "the next slot is 2030-01-09 17:00" "$f" || fail "thumbnail or publish_at not drafted: $(cat "$f")"
[ "$(grep -c '^title:' "$f")" = 1 ] || fail "old title line kept"
[ "$(dims "$SV_MEDIA_DIR/a/thumbnail.jpg")" = mjpeg,640,360 ] || fail "thumbnail is not a JPEG of the plate Still: $(dims "$SV_MEDIA_DIR/a/thumbnail.jpg")"
[ "$(sql "SELECT title || '|' || thumbnail || '|' || publish_at FROM packaging WHERE slug = 'a'")" = "a: the MCP leak, fixed|thumbnail.jpg|" ] \
  || fail "packaging row not written"
grep -qF "## Gate 2" "$f" && grep -qF "## Assembly" "$f" || fail "Gate 2 section missing or Assembly lost: $(cat "$f")"
grep -qF '<script>' "$t/stdin" && grep -qF 'Version 2.1 fixes the token leak.' "$t/stdin" || fail "title worker not given the Script"
grep -q 'https://\|source_url\|Working a' "$t/stdin" && fail "title worker given more than the Script: $(cat "$t/stdin")"
n=$(calls); gate2
[ "$(calls)" = "$n" ] || fail "Packaging drafted again for a Video that has one"
# a Friday: the next slot is Monday; an unusable title twice: the working title; no plate Still: a frame of final.mp4
video b
sql "DELETE FROM shots WHERE slug = 'b'"
FAKE_TITLE='{"title": "<b>Leak</b>"}' SV_TODAY=2030-01-11 gate2
[ "$(fm "$q/ready/b.md" title)" = '"Working b"' ] || fail "unusable title used: $(fm "$q/ready/b.md" title)"
grep -qF "the next slot is 2030-01-14 17:00" "$q/ready/b.md" || fail "next slot after a Friday is not Monday 17:00"
[ "$(dims "$SV_MEDIA_DIR/b/thumbnail.jpg")" = mjpeg,320,568 ] || fail "no plate: thumbnail is not a frame of final.mp4"

# --- 2. Gate 2: the draft passes unedited; the Founder's edits are checked, a bad one Held with why, never fixed
reconcile
[ -f "$q/ready/a.md" ] || fail "Gate 2 file not in ready/"
sed -i 's/^publish_at:.*/publish_at: 2030-01-09 17:00/' "$q/ready/a.md"; mv "$q/ready/a.md" "$q/approved/"; reconcile
[ "$(state a)" = gate2_approved ] || fail "draft with a publish time not approved: $(state a) $(hold a)"
video c; gate2; reconcile
sed -i 's/^title: .*/title: "Better <title>"/' "$q/ready/c.md"; mv "$q/ready/c.md" "$q/approved/"; reconcile
[ "$(state c)" = flagged ] && grep -qF "title" <<< "$(hold c)" || fail "title with < not Held: $(state c) $(hold c)"
[ -f "$q/flagged/c.md" ] && grep -qF 'Better <title>' "$q/flagged/c.md" || fail "Held file moved or its edit changed"
grep -qi flagged <<< "$(hold c)" && fail "Founder-facing hold says flagged"
long=$(printf 'x%.0s' $(seq 101))
head -c 2200000 /dev/urandom > "$SV_MEDIA_DIR/c/big.png"
for edit in "s/^title: .*/title: $long/" "s/^title: .*/title: \"c: Founder title\"/; s/^thumbnail: .*/thumbnail: ..\/a\/thumbnail.jpg/" \
            "s/^thumbnail: .*/thumbnail: final.mp4/" "s/^thumbnail: .*/thumbnail: thumbnail.jpg/; s/^publish_at: .*/publish_at: 2020-01-06 17:00/" \
            "s/^publish_at: .*/publish_at: next friday/" "s/^publish_at: .*/publish_at: 2030-01-10/" \
            "s/^publish_at: .*/publish_at: 2030-01-10 09:30/; s/^thumbnail: .*/thumbnail: big.png/"; do
  sed -i "$edit" "$q/flagged/c.md"; mv "$q/flagged/c.md" "$q/approved/"; reconcile
  [ "$(state c)" = flagged ] || fail "bad edit ($edit) not Held: $(state c)"
done
grep -qF "thumbnail" <<< "$(hold c)" || fail "hold does not name the bad key: $(hold c)"
sed -i "s/^publish_at: .*/publish_at: 2030-01-10T09:30/; s/^thumbnail: .*/thumbnail: thumbnail.jpg/" "$q/flagged/c.md"; mv "$q/flagged/c.md" "$q/approved/"; reconcile
[ "$(state c)" = gate2_approved ] && [ -z "$(hold c)" ] || fail "fixed edits not approved: $(state c) $(hold c)"
[ "$(sql "SELECT title || '|' || thumbnail || '|' || publish_at FROM packaging WHERE slug = 'c'")" = "c: Founder title|thumbnail.jpg|2030-01-10 09:30" ] \
  || fail "Founder's edits not in packaging: $(sql "SELECT * FROM packaging WHERE slug = 'c'")"
sql "UPDATE packaging SET title = 'c: tampered' WHERE slug = 'c'"  # the DB owns it now: a later file edit is not read
sed -i 's/^title: .*/title: Changed after Gate 2/' "$q/approved/c.md"; reconcile
[ "$(sql "SELECT title FROM packaging WHERE slug = 'c'")" = "c: tampered" ] || fail "a file edit after Gate 2 was read"
sql "UPDATE packaging SET title = 'c: Founder title' WHERE slug = 'c'"
# moved to approved/ before its draft: Held; moved again it goes back to Gate 2 and gets one
video d; sed -i 's/^opp_id: o-d$/opp_id: o-d\nthumbnail:\npublish_at: 2030-01-09 17:00/' "$q/ready/d.md"
mv "$q/ready/d.md" "$q/approved/"; reconcile
[ "$(state d)" = flagged ] || fail "Gate 2 passed with no Packaging: $(state d)"
mv "$q/flagged/d.md" "$q/approved/"; reconcile
[ "$(state d)" = gate2_pending ] || fail "Held with no Packaging not back at Gate 2: $(state d)"

# --- 3. a token file other than mode 600 is refused before any request
printf '{"client_id": "cid", "client_secret": "csecret", "refresh_token": "rt"}' > "$SV_CONFIG_DIR/youtube-upload"
chmod 640 "$SV_CONFIG_DIR/youtube-upload"
distribute && fail "distribute.py ran with a group-readable token"
[ ! -s "$log" ] || fail "a request was made with a group-readable token: $(cat "$log")"
[ "$(state a)" = gate2_approved ] || fail "state changed with no token"
grep -qF "mode 600" <<< "$(att auth)" || fail "refused token not in Attention: $(att auth)"
[ -z "$(att a)$(att c)" ] || fail "token problem raised per Video"
chmod 600 "$SV_CONFIG_DIR/youtube-upload"
# a refresh refused with invalid_grant (revoked, or a Testing consent screen after 7 days): one item, kept current, no upload
touch "$t/srv/revoked"; distribute && fail "distribute.py ran with a revoked token"
[ "$(sql "SELECT count(*) FROM attention WHERE slug = 'UPLOAD-auth' AND resolved_at IS NULL")" = 1 ] && grep -qF "invalid_grant" <<< "$(att auth)" \
  && grep -qF "bin/youtube-auth.py" <<< "$(att auth)" || fail "invalid_grant not one UPLOAD-auth item naming youtube-auth.py: $(att auth)"
[ "$(jq -c 'select(.path != "/token")' "$log" | wc -l)" = 0 ] || fail "a YouTube request was made with a refused token"
[ "$(state a)$(state c)" = gate2_approvedgate2_approved ] || fail "a refused token Held or moved a Video"
touch "$t/srv/revoked"; distribute && fail "distribute.py ran with a revoked token"
[ "$(sql "SELECT count(*) || '|' || count(resolved_at) FROM attention WHERE slug = 'UPLOAD-auth'")" = "1|0" ] \
  || fail "UPLOAD-auth not one item kept open over two refused runs: $(sql "SELECT * FROM attention WHERE slug = 'UPLOAD-auth'")"
reconcile; [ -n "$(att auth)" ] || fail "reconcile resolved UPLOAD-auth"
# an item of a Video no longer waiting to be sent is resolved
sql "INSERT INTO attention (slug, message) VALUES ('UPLOAD-c', 'x'); UPDATE videos SET state = 'rejected' WHERE slug = 'c'"; distribute || true
[ -z "$(att c)" ] || fail "Attention of a rejected Video left open: $(att c)"
sql "UPDATE videos SET state = 'gate2_approved' WHERE slug = 'c'"

# --- 4. one session per approved Video: private, publishAt, not for kids, synthetic media, sources and AI line; then
# its thumbnail; scheduled, file in published/
distribute || { cat "$t/err"; fail "distribute.py failed"; }
[ "$(inserts a)" = 1 ] && [ "$(inserts c)" = 1 ] || fail "not one insert each: a $(inserts a), c $(inserts c)"
b=$(jq -r 'select(.method == "POST" and .query.uploadType == "resumable") | .body' "$log" | jq -c 'select(.snippet.title == "a: the MCP leak, fixed")')
[ "$(jq -c .status <<< "$b")" = '{"privacyStatus":"private","selfDeclaredMadeForKids":false,"containsSyntheticMedia":true,"publishAt":"2030-01-09T17:00:00+00:00"}' ] \
  || fail "status wrong: $(jq -c .status <<< "$b")"
[ "$(jq -c .paidProductPlacementDetails <<< "$b")" = '{"hasPaidProductPlacement":false}' ] || fail "paid promotion not answered"
[ "$(jq -r .snippet.description <<< "$b")" = "Sources:
https://github.com/x/y/releases/tag/v2.1
https://example.com/advisory

The voice and some visuals in this video are AI-made." ] || fail "description wrong: $(jq -r .snippet.description <<< "$b")"
jq -e 'select(.method == "POST" and .query.uploadType == "resumable") | .query.part == "snippet,status,paidProductPlacementDetails" and .x_length != null' "$log" > /dev/null \
  || fail "session start lacks part or X-Upload-Content-Length"
[ "$(jq -r 'select(.method == "PUT") | .chunked' "$log" | sort -u)" = false ] || fail "bytes sent chunked, not with Content-Length"
id=$(sql "SELECT video_id FROM uploads WHERE slug = 'a'")
[ -n "$id" ] || fail "video id not stored"
cmp -s "$t/srv/received-${id#vid-}" "$SV_MEDIA_DIR/a/final.mp4" || fail "bytes received are not final.mp4"
jq -e --arg id "$id" 'select(.path == "/upload/youtube/v3/thumbnails/set" and .query.videoId == $id and .type == "image/jpeg")' "$log" > /dev/null \
  || fail "thumbnail not set on $id"
[ "$(state a)" = scheduled ] && [ "$(state c)" = scheduled ] || fail "not scheduled: $(state a) $(state c)"
[ -z "$(att a)" ] || fail "Attention not resolved once scheduled: $(att a)"
[ -z "$(att auth)" ] || fail "UPLOAD-auth not resolved once the token works"
reconcile; [ -f "$q/published/a.md" ] || fail "scheduled file not in published/"
# a re-run, even with the Video set back to gate2_approved, sends nothing twice
n=$(wc -l < "$log"); distribute; [ "$(wc -l < "$log")" = "$n" ] || fail "a re-run made requests"
sql "UPDATE videos SET state = 'gate2_approved' WHERE slug = 'a'"; distribute
[ "$(inserts a)" = 1 ] && [ "$(puts)" = 2 ] || fail "a Video with a video id was sent again"
[ "$(state a)" = scheduled ] || fail "a Video with a video id not scheduled again"

# --- 5. an interrupted send is tried again next run and resumes after the bytes YouTube has, with no second insert
video r; gate2; mv "$q/ready/r.md" "$q/approved/"; reconcile
touch "$t/srv/interrupt"; distribute || true
reconcile  # leaves the item to distribute.py
[ "$(state r)" = gate2_approved ] && [ -n "$(att r)" ] || fail "interrupted send not in Attention: $(state r) $(att r)"
touch "$t/srv/busy"; distribute || fail "a 5xx from YouTube failed the run"
[ "$(state r)" = gate2_approved ] && [ "$(att r | wc -l)" = 1 ] || fail "a 5xx is not one Attention item, tried next run: $(state r) $(att r)"
distribute || { cat "$t/err"; fail "resume failed"; }
[ "$(state r)" = scheduled ] && [ "$(inserts r)" = 1 ] || fail "not resumed with one insert: $(state r), $(inserts r)"
id=$(sql "SELECT video_id FROM uploads WHERE slug = 'r'")
jq -e 'select(.method == "PUT" and .range != null and (.range | startswith("bytes 1000-")))' "$log" > /dev/null || fail "did not resume at byte 1000"
cmp -s "$t/srv/received-${id#vid-}" "$SV_MEDIA_DIR/r/final.mp4" || fail "resumed bytes are not final.mp4"
[ -z "$(att r)" ] || fail "Attention not resolved after resume"

# --- 6. a session that ended with no video id Holds; only the Founder's approval at Gate 2 starts a new one
video e; gate2; mv "$q/ready/e.md" "$q/approved/"; reconcile
touch "$t/srv/interrupt"; distribute || true
touch "$t/srv/expire"; distribute || true
[ "$(state e)" = flagged ] && grep -qF "YouTube Studio" <<< "$(hold e)" || fail "ended session not Held: $(state e) $(hold e)"
[ "$(inserts e)" = 1 ] || fail "a second session started without the Founder"
reconcile; mv "$q/flagged/e.md" "$q/approved/"; reconcile
[ "$(state e)" = gate2_approved ] || fail "re-approved not at gate2_approved: $(state e) $(hold e)"
distribute || { cat "$t/err"; fail "send after re-approval failed"; }
[ "$(state e)" = scheduled ] && [ "$(inserts e)" = 2 ] || fail "re-approval did not send it once more: $(state e), $(inserts e)"

# --- 6b. approved as drafted, with no publish_at: a private draft, sent with no publishAt and kept private
video n; gate2; reconcile; mv "$q/ready/n.md" "$q/approved/"; reconcile
[ "$(state n)" = gate2_approved ] || fail "unedited draft not approved: $(state n) $(hold n)"
distribute || { cat "$t/err"; fail "private draft not sent"; }
b=$(jq -r 'select(.method == "POST" and .query.uploadType == "resumable") | .body' "$log" | jq -c 'select(.snippet.title | startswith("n: "))')
[ "$(jq -c .status <<< "$b")" = '{"privacyStatus":"private","selfDeclaredMadeForKids":false,"containsSyntheticMedia":true}' ] || fail "private draft's status wrong: $(jq -c .status <<< "$b")"
[ "$(state n)" = scheduled ] && [ "$(inserts n)" = 1 ] || fail "private draft not sent once: $(state n) $(inserts n)"

# --- 7. a session URI on another host is refused before the token goes there; a publish time passed is Held
video h; gate2; mv "$q/ready/h.md" "$q/approved/"; reconcile
touch "$t/srv/elsewhere"; distribute || true
jq -e 'select(.host != null and (.host | startswith("localhost")))' "$log" > /dev/null && fail "a request went to the other host"
[ "$(state h)" = gate2_approved ] && grep -qF "session" <<< "$(att h)" || fail "foreign session not in Attention: $(state h) $(att h)"
[ "$(sql "SELECT count(*) FROM uploads WHERE slug = 'h'")" = 0 ] || fail "foreign session stored"
distribute; [ "$(state h)" = scheduled ] || fail "not sent on the next run"
video p; gate2; mv "$q/ready/p.md" "$q/approved/"; reconcile
sql "UPDATE packaging SET publish_at = '2020-01-06 17:00' WHERE slug = 'p'"
distribute
[ "$(state p)" = flagged ] && grep -qF "publish_at" <<< "$(hold p)" && [ "$(inserts p)" = 0 ] || fail "past publish time not Held: $(state p) $(hold p)"
# ... also before resuming
video s; gate2; mv "$q/ready/s.md" "$q/approved/"; reconcile
touch "$t/srv/interrupt"; distribute || true
sql "UPDATE packaging SET publish_at = '2020-01-06 17:00' WHERE slug = 's'"; n=$(puts)
distribute
[ "$(state s)" = flagged ] && [ "$(puts)" = "$n" ] || fail "resumed after the publish time passed"

# --- 8. two runs at once: one session stored, the file sent once
video w; gate2; mv "$q/ready/w.md" "$q/approved/"; reconcile
touch "$t/srv/slow"; n=$(puts)
distribute & d1=$!; sleep 0.3; distribute || true; wait $d1 || true
[ "$(state w)" = scheduled ] && [ "$(( $(puts) - n ))" = 1 ] && [ "$(inserts w)" = 2 ] || fail "two runs sent it twice"

# --- 9. youtube-auth.py: youtube.upload scope only, state checked, token file written mode 600
printf '{"installed": {"client_id": "cid", "client_secret": "csecret"}}' > "$SV_CONFIG_DIR/youtube-client.json"
chmod 644 "$SV_CONFIG_DIR/youtube-client.json"
(cd "$repo" && timeout 5 bin/youtube-auth.py) > "$t/auth.out" 2>&1 && fail "youtube-auth.py ran with a readable client file"
grep -q 'accounts.google.com' "$t/auth.out" && fail "youtube-auth.py asked for sign-in with a readable client file"
chmod 600 "$SV_CONFIG_DIR/youtube-client.json"; chmod 644 "$SV_CONFIG_DIR/youtube-upload"  # rewritten, and made 600
(cd "$repo" && timeout 20 bin/youtube-auth.py) > "$t/auth.out" 2>&1 & auth=$!
for _ in $(seq 50); do grep -q 'https://accounts.google.com' "$t/auth.out" && break; sleep 0.1; done
url=$(grep -o 'https://accounts.google.com[^ ]*' "$t/auth.out")
param() { python3 -c 'import sys, urllib.parse as u; print(u.parse_qs(u.urlsplit(sys.argv[1]).query)[sys.argv[2]][0])' "$url" "$1"; }
[ "$(param scope)" = https://www.googleapis.com/auth/youtube.upload ] || fail "scope is not youtube.upload only: $(param scope)"
[ "$(param code_challenge_method)" = S256 ] && [ "$(param access_type)" = offline ] || fail "no PKCE or offline access"
redirect=$(param redirect_uri)
[[ $redirect == http://127.0.0.1:* ]] || fail "redirect is not loopback: $redirect"
curl -s "$redirect/?code=bad&state=wrong" > /dev/null || true
curl -s "$redirect/?code=good&state=$(param state)" > /dev/null
wait $auth || { cat "$t/auth.out"; fail "youtube-auth.py failed"; }
[ "$(stat -c %a "$SV_CONFIG_DIR/youtube-upload")" = 600 ] || fail "token file not mode 600"
[ "$(jq -c . "$SV_CONFIG_DIR/youtube-upload")" = '{"client_id":"cid","client_secret":"csecret","refresh_token":"rt-new"}' ] \
  || fail "token file wrong: $(cat "$SV_CONFIG_DIR/youtube-upload")"
jq -e 'select(.path == "/token" and (.body | contains("grant_type=authorization_code")) and (.body | contains("code_verifier=")))' "$log" > /dev/null \
  || fail "code not exchanged with its verifier"
echo "distribute_test: ok"
