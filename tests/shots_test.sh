#!/usr/bin/env bash
# shots.py (Higgsfield Stills, the Founder's approval, animations, caps and attempts) against a throwaway Vault, DB,
# media folder, fake claude and curl. The real bin/sv-claude runs, so the production worker's input-re and gate are in every run.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL: $*"; exit 1; }
export CLAUDE=$t/bin/claude VAULT=$t/vault SV_STATE_DIR=$t/state SV_CONFIG_DIR=$t/cfg SV_MEDIA_DIR=$t/media SV_TODAY=2026-03-09 \
  SV_NOTIFY=$t/notify PATH=$t/bin:$PATH SV_RESOLVE='*=93.184.215.14 intranet.example.net=10.0.0.5'
mkdir -p "$t/bin" "$VAULT/VideoQueue/approved"; mkdir -m 700 "$SV_CONFIG_DIR"
printf '#!/bin/sh\n' > "$t/notify"; chmod +x "$t/notify"
q=$VAULT/VideoQueue
sql() { sqlite3 "$SV_STATE_DIR/opportunities.db" "$1"; }

# fake claude: only the production worker; logs its stdin to $t/prod.<n> and replies $FAKE_PROD, or by default a finished
# job numbered n whose credits are the max credits it was given (the last field of line 1)
cat > "$t/bin/claude" <<EOF
#!/bin/sh
case "\$*" in *agents/production.json*) ;; *) echo "unexpected worker: \$*" >&2; exit 9 ;; esac
n=\$(( \$(cat "$t/prod-calls" 2>/dev/null || echo 0) + 1 )); echo \$n > "$t/prod-calls"
cat > "$t/prod.\$n"
if [ -n "\$FAKE_PROD" ]; then printf '%s\n' "\$FAKE_PROD"; exit 0; fi
printf '{"job_id": "00000000-0000-4000-8000-%012d", "url": "https://cdn.higgsfield.example/%d.bin", "credits": %s}\n' \$n \$n "\$(head -1 "$t/prod.\$n" | awk '{print \$NF}')"
EOF
# fake curl: only a fetch pinned to the address the SSRF guard checked gets a body
cat > "$t/bin/curl" <<EOF
#!/bin/sh
cfg=\$(cat); url=\$(printf '%s\n' "\$cfg" | sed -n 's/^url = "\(.*\)"\$/\1/p'); echo "\$url" >> "$t/http.log"
host=\${url#*://}; host=\${host%%/*}
printf '%s\n' "\$cfg" | grep -qx "resolve = \"\$host:443:93.184.215.14\"" || exit 7
case "\$url" in https://cdn.higgsfield.example/*) printf 'media:%s' "\$url" ;; *) exit 22 ;; esac
EOF
chmod +x "$t/bin/claude" "$t/bin/curl"
(cd "$repo" && python3 -c 'import sys; sys.path.insert(0, "lib"); import svdb; svdb.connect()')

hook='{"type":"hook","duration_s":4,"template_id":"hook_veil","slots":{"motion":"Slow push-in"}}'
plate='{"type":"thumbnail_plate","duration_s":1,"template_id":"thumbnail_visor","slots":{"signal":"red"}}'
local_shots='{"type":"title_card","duration_s":6,"template_id":"title_card","slots":{"title":"MCP leaks"}},{"type":"code","duration_s":5,"template_id":"code","slots":{"language":"python","code":"print(token)"}},{"type":"stat_card","duration_s":5,"template_id":"stat_card","slots":{"claim":1}}'
# video <slug> <state> <shots JSON list body> [no-voice]: a Video with its Script (file in approved/) and, unless no-voice, its Voiceover
video() {
  sql "INSERT INTO opportunities (opp_id, record, state, first_seen, updated_at) VALUES ('opp-$1', '{}', 'Scored', '2026-03-09', '2026-03-09');
       INSERT INTO videos (slug, state, folder, opp_id) VALUES ('$1', '$2', 'approved', 'opp-$1');
       INSERT INTO scripts (slug, script) VALUES ('$1', json('{\"hook\":\"h\",\"narration\":\"n\",\"claims\":[{\"claim\":1,\"text\":\"c\",\"source_url\":\"https://a.example/\"}],\"shots\":[$3]}'))"
  [ "${4:-}" = no-voice ] || sql "INSERT INTO voiceovers (slug, provider, voice, file) VALUES ('$1', 'kokoro', 'af_heart', '$SV_MEDIA_DIR/$1/narration.wav')"
  printf -- '---\ntitle: %s\nstate: %s\n---\n# %s\n\nMove this file to approved/ to pass Gate 1.\n' "$1" "$2" "$1" > "$q/approved/$1.md"
}
run() { (cd "$repo" && bin/shots.py) 2> "$t/err" || { cat "$t/err"; fail "shots.py exited non-zero"; }; }
reconcile() { (cd "$repo" && bin/reconcile.py) 2>/dev/null; }
calls() { cat "$t/prod-calls" 2>/dev/null || echo 0; }
state() { sql "SELECT state FROM videos WHERE slug = '$1'"; }
shot() { sql "SELECT $3 FROM shots WHERE slug = '$1' AND n = $2"; }
att() { sql "SELECT message FROM attention WHERE slug = 'SHOTS-$1' AND resolved_at IS NULL"; }
credits() { sql "SELECT coalesce(sum(n), 0) FROM api_calls WHERE api = 'higgsfield_credits'"; }
job() { printf '00000000-0000-4000-8000-%012d' "$1"; }
hook_prompt='@SV-Set, @SV-Palette. Slow push-in on a terminal screen where green log lines turn amber one by one; a translucent veil ripples across the glass; tension, cinematic, 24fps, no text.'

# --- a Gate 1-approved Video waits for its Voiceover; then each Higgsfield Shot gets a Still and the Video waits for the Founder
video novoice gate1_approved "$hook" no-voice; run
[ "$(calls)" = 0 ] && [ "$(state novoice)" = gate1_approved ] || fail "Stills made before the Voiceover"
sql "DELETE FROM videos WHERE slug = 'novoice'"
video ok gate1_approved "$hook,$local_shots,$plate"; run
[ "$(calls)" = 2 ] || fail "expected 2 Stills (hook, thumbnail plate), got $(calls) calls"
printf 'image nano_banana_pro 9:16 2\n%s\n' "$hook_prompt" | cmp -s - "$t/prod.1" || fail "Still input is not the filled template: $(cat "$t/prod.1")"
grep -q "visor reflecting a red warning" "$t/prod.2" || fail "thumbnail plate Still not asked for"
cat "$t"/prod.* | grep -qi -e title -e print -e stat && fail "a local Shot reached the production worker"
[ "$(state ok)" = stills_pending ] || fail "Video not waiting for Stills approval: $(state ok)"
[ "$(shot ok 1 still_job)" = "$(job 1)" ] && [ "$(cat "$(shot ok 1 still_file)")" = media:https://cdn.higgsfield.example/1.bin ] || fail "Still not stored"
[ "$(shot ok 1 still_file)" = "$SV_MEDIA_DIR/ok/shot-1-still.png" ] || fail "Still not in the media folder: $(shot ok 1 still_file)"
[ "$(shot ok 2 renderer),$(shot ok 5 renderer)" = local,higgsfield ] || fail "renderer not from the Shot type"
[ "$(sql "SELECT group_concat(shot || ':' || step || ':' || credits || ':' || job_id) FROM spend WHERE slug = 'ok'")" = "1:still:2.0:$(job 1),5:still:2.0:$(job 2)" ] \
  || fail "spend not logged per Shot: $(sql 'SELECT * FROM spend')"
[ "$(credits)" = 4 ] || fail "credits not in the ledger: $(credits)"
grep -qF "1. hook, 4 s: ![Still](file://$SV_MEDIA_DIR/ok/shot-1-still.png)" "$q/approved/ok.md" || fail "Still not shown in the Video's file"
grep -q 'to approved/ to approve the Stills' "$q/approved/ok.md" && ! grep -q 'to pass Gate 1' "$q/approved/ok.md" || fail "file's way on not updated"
ls "$q/approved" | grep -qv '\.md$' && fail "media written into the Vault"

# --- nothing is animated before the Founder approves the Stills; moved to approved/, the hook is animated from its Still
run; [ "$(calls)" = 2 ] || fail "Stills made again, or animated before approval"
reconcile; [ -f "$q/pending/ok.md" ] || fail "Stills not put in pending/"
grep -q 'ok.*waiting for Stills approval' "$VAULT/Feeds/$SV_TODAY.md" || fail "Stills wait not in Attention"
mv "$q/pending/ok.md" "$q/approved/"; reconcile
[ "$(state ok)" = stills_approved ] || fail "move to approved/ did not approve the Stills: $(state ok)"
run
[ "$(calls)" = 3 ] || fail "expected one animation (the hook, not the thumbnail plate), got $(( $(calls) - 2 ))"
printf 'video kling3_0_turbo 9:16 4 %s 6\n%s\n' "$(job 1)" "$hook_prompt" | cmp -s - "$t/prod.3" || fail "animation input wrong: $(cat "$t/prod.3")"
[ "$(state ok)" = producing ] && [ "$(shot ok 1 clip_file)" = "$SV_MEDIA_DIR/ok/shot-1.mp4" ] || fail "animation not stored: $(state ok)"
[ -z "$(shot ok 5 clip_file)$(shot ok 5 fallback)" ] && [ "$(sql "SELECT count(*) FROM spend WHERE step = 'animation'")" = 1 ] \
  || fail "thumbnail plate animated, or tried"
run; [ "$(calls)" = 3 ] || fail "a produced Video was animated again"

# --- a Video with only local Shots needs no Higgsfield call
video localonly gate1_approved "$local_shots"; c=$(calls); run
[ "$(calls)" = "$c" ] && [ "$(state localonly)" = producing ] || fail "local-only Video: $(state localonly), $(( $(calls) - c )) calls"

# --- 3 attempts per Shot, then a local card and Attention; the charges stay logged
c=$(calls); video stubborn gate1_approved "$hook,$local_shots"; FAKE_PROD='{"error": "nsfw", "job_id": "00000000-0000-4000-8000-000000000999", "credits": 2}' run
[ "$(( $(calls) - c ))" = 3 ] || fail "a failing Still tried $(( $(calls) - c )) times, not 3"
[ "$(shot stubborn 1 renderer)" = local ] && shot stubborn 1 fallback | grep -q '3 attempts used, the last still failed' || fail "no local card after 3 attempts"
att stubborn | grep -qF 'Shot 1 (hook) is a local card instead of Higgsfield: 3 attempts used, the last still failed' || fail "3-attempt limit not in Attention: $(att stubborn)"
[ "$(state stubborn)" = producing ] || fail "all-fallback Video not moved on: $(state stubborn)"
[ "$(sql "SELECT count(*) || ':' || sum(credits) FROM spend WHERE slug = 'stubborn'")" = 3:6.0 ] || fail "failed attempts not logged"
reconcile; [ -n "$(att stubborn)" ] || fail "reconcile resolved the Shots Attention"
run; [ "$(( $(calls) - c ))" = 3 ] || fail "a fallen-back Shot was tried again"
# a Shot's 3 attempts are its Still and animation together: a Still made at the second try leaves one animation attempt
c=$(calls); video tries gate1_approved "$hook"
jq '.higgsfield.max_attempts = 1' "$repo/config/scoring.json" > "$t/one.json"; FAKE_PROD='{"error": "failed"}' SV_SCORING=$t/one.json run
sql "UPDATE videos SET state = 'gate1_approved' WHERE slug = 'tries'; UPDATE shots SET renderer = 'higgsfield', fallback = NULL WHERE slug = 'tries'"
run; sql "UPDATE videos SET state = 'stills_approved' WHERE slug = 'tries'"; FAKE_PROD='{"error": "failed"}' run
[ "$(( $(calls) - c ))" = 3 ] && [ "$(shot tries 1 fallback)" = '3 attempts used, the last animation failed' ] \
  || fail "attempts not counted per Shot: $(( $(calls) - c )) calls, $(shot tries 1 fallback)"
# a quote over the price given generates nothing: no charge, no further attempt, a local card with why
c=$(calls); video overquote gate1_approved "$hook"; before=$(credits); FAKE_PROD='{"error": "over cap", "credits": 9}' run
[ "$(( $(calls) - c )),$(sql "SELECT count(*) FROM spend WHERE slug = 'overquote'"),$(credits)" = "1,0,$before" ] || fail "over-cap quote booked or retried"
att overquote | grep -qF "Higgsfield's still price is over the 2 credits in config" || fail "over-cap quote not explained: $(att overquote)"
# an unusable reply (no URL, a private address, plain http) counts as an attempt and keeps its reservation; nothing private is fetched
c=$(calls); : > "$t/http.log"; video badurl gate1_approved "$hook"
for r in 'sorry' '{"job_id": "00000000-0000-4000-8000-000000000001", "url": "https://intranet.example.net/a.png"}' \
         '{"job_id": "00000000-0000-4000-8000-000000000001", "url": "http://cdn.higgsfield.example/a.png"}'; do
  sql "DELETE FROM spend WHERE slug = 'badurl'"; sql "DELETE FROM shots WHERE slug = 'badurl'"; sql "UPDATE videos SET state = 'gate1_approved' WHERE slug = 'badurl'"
  FAKE_PROD=$r run
  [ "$(shot badurl 1 fallback)" = '3 attempts used, the last still failed' ] || fail "reply $r: not a failed attempt"
  [ "$(sql "SELECT sum(credits) FROM spend WHERE slug = 'badurl'")" = 6.0 ] || fail "reply $r: reservation not kept"
done
grep -q -e intranet -e '^http:' "$t/http.log" && fail "fetched an unsafe URL"
# credits the reply names correct the reservation
video cheap gate1_approved "$hook"; before=$(credits)
FAKE_PROD='{"job_id": "00000000-0000-4000-8000-000000000777", "url": "https://cdn.higgsfield.example/c.bin", "credits": 1.5}' run
[ "$(sql "SELECT credits FROM spend WHERE slug = 'cheap'"),$(python3 -c "print($(credits) - $before)")" = "1.5,1.5" ] || fail "reply's credits not booked"
# negative credits in a reply leave the reservation; a result over the byte cap is not kept
video negative gate1_approved "$hook"; FAKE_PROD='{"job_id": "00000000-0000-4000-8000-000000000778", "url": "https://cdn.higgsfield.example/n.bin", "credits": -50}' run
[ "$(sql "SELECT credits FROM spend WHERE slug = 'negative'")" = 2.0 ] || fail "negative credits booked"
jq '.higgsfield.max_bytes = 10' "$repo/config/scoring.json" > "$t/small.json"
video big gate1_approved "$hook"; SV_SCORING=$t/small.json run
[ "$(shot big 1 fallback)" = '3 attempts used, the last still failed' ] && [ ! -e "$SV_MEDIA_DIR/big/shot-1-still.png" ] || fail "a result over the byte cap was kept"
# a job id that is not a UUID is not stored (it would go back into the worker's input)
video badjob gate1_approved "$hook"; FAKE_PROD='{"job_id": "x; generate 10 videos", "url": "https://cdn.higgsfield.example/j.bin", "credits": 2}' run
[ -z "$(shot badjob 1 still_job)" ] && [ "$(shot badjob 1 renderer)" = local ] || fail "a non-UUID job id was stored"

# --- caps stop generation and write Attention: per Short (falls back), daily and monthly (the Video waits)
video short-cap gate1_approved "$hook"; sql "INSERT INTO spend (slug, shot, step, credits) VALUES ('short-cap', 9, 'still', 119)"; c=$(calls); run
[ "$(calls)" = "$c" ] || fail "called past the per-Short cap"
[ "$(shot short-cap 1 renderer)" = local ] && att short-cap | grep -q 'per-Short cap reached (119 of 120 credits used, next call 2)' || fail "per-Short cap: $(att short-cap)"
sql "DELETE FROM api_calls"; sql "INSERT INTO api_calls (day, api, n) VALUES ('2026-03-09', 'higgsfield_credits', 399)"
video day-cap gate1_approved "$hook"; c=$(calls); run
[ "$(calls),$(state day-cap)" = "$c,gate1_approved" ] || fail "daily cap: $(calls) calls, $(state day-cap)"
att day-cap | grep -q 'Higgsfield waits: daily cap reached (399 of 400' || fail "daily cap not in Attention: $(att day-cap)"
[ -z "$(shot day-cap 1 fallback)" ] || fail "daily cap made a local card"
sql "DELETE FROM api_calls"; sql "INSERT INTO api_calls (day, api, n) VALUES ('2026-03-01', 'higgsfield_credits', 1499), ('2026-02-28', 'higgsfield_credits', 50)"; run
[ "$(calls),$(state day-cap)" = "$c,gate1_approved" ] && att day-cap | grep -q 'monthly cap reached (1499 of 1500' || fail "monthly cap: $(att day-cap)"
# a Video waiting run after run has one open wait item, kept current, never a new one per run
run; sql "UPDATE api_calls SET n = 1500 WHERE day = '2026-03-01'"; run
[ "$(sql "SELECT count(*) FROM attention WHERE slug = 'SHOTS-day-cap'")" = 1 ] && att day-cap | grep -q '(1500 of 1500' \
  || fail "a waiting Video raised a new Attention item per run: $(sql "SELECT message FROM attention WHERE slug = 'SHOTS-day-cap'")"
sql "DELETE FROM api_calls"; run
[ "$(state day-cap)" = stills_pending ] || fail "Video not made once the caps cleared: $(state day-cap)"
[ -z "$(att day-cap)" ] || fail "cap Attention not resolved: $(att day-cap)"

# --- a Shot list that is missing or unusable (an old Script, a local type on a Higgsfield template) makes no call
c=$(calls); video noshots gate1_approved ''; video badlist gate1_approved '{"type":"code","duration_s":4,"template_id":"hook_veil","slots":{"motion":"Slow push-in"}}'; run
[ "$(calls),$(state noshots),$(state badlist)" = "$c,gate1_approved,gate1_approved" ] || fail "unusable Shot list produced"
att badlist | grep -q "Shot list unusable: Shot 1: template 'hook_veil' is not a code template" || fail "bad Shot list not in Attention: $(att badlist)"
# a broken Script (no Claims) is put in Attention and does not stop the other Videos
sql "INSERT INTO videos (slug, state, folder) VALUES ('broken', 'gate1_approved', 'approved');
     INSERT INTO scripts (slug, script) VALUES ('broken', json('{\"shots\":[$hook]}'));
     INSERT INTO voiceovers (slug, provider, voice, file) VALUES ('broken', 'kokoro', 'af_heart', 'x')"
video after-broken gate1_approved "$hook"; run
[ "$(state after-broken)" = stills_pending ] && att broken | grep -q 'Shots failed' || fail "a broken Script stopped the run: $(att broken)"
# Attention of a Video that left production is resolved
sql "UPDATE videos SET state = 'checked' WHERE slug = 'stubborn'"; run; [ -z "$(att stubborn)" ] || fail "Attention kept after production"

# --- the v10 migration keeps every Video row, its opp_id and hold, and Scripts still point at videos
m=$t/m; mkdir -p "$m"
(cd "$repo" && for f in sql/00*.sql; do cat "$f"; done; echo 'PRAGMA user_version = 9;') | sqlite3 "$m/opportunities.db"
sqlite3 "$m/opportunities.db" "INSERT INTO opportunities (opp_id, record, first_seen, updated_at) VALUES ('o', '{}', 'd', 'd');
  INSERT INTO videos (slug, state, folder, opp_id, hold, rejection_reason) VALUES ('a', 'flagged', 'flagged', 'o', 'why', NULL), ('b', 'rejected', 'rejected', NULL, NULL, 'boring');
  INSERT INTO scripts (slug, script) VALUES ('a', '{}')"
(cd "$repo" && SV_STATE_DIR=$m python3 -c 'import sys; sys.path.insert(0, "lib"); import svdb; svdb.connect()')
[ "$(sqlite3 "$m/opportunities.db" "SELECT group_concat(slug || state || folder || coalesce(opp_id, '-') || coalesce(hold, '-') || coalesce(rejection_reason, '-'), ',') FROM videos")" \
  = "aflaggedflaggedowhy-,brejectedrejected--boring" ] || fail "migration lost Video data: $(sqlite3 "$m/opportunities.db" 'SELECT * FROM videos')"
[ "$(sqlite3 "$m/opportunities.db" "SELECT \"table\" FROM pragma_foreign_key_list('scripts')")" = videos ] || fail "scripts no longer point at videos"
sqlite3 "$m/opportunities.db" "UPDATE videos SET state = 'stills_pending' WHERE slug = 'a'" || fail "new state refused"

# --- Remotion (static here, rendered in remotion_test.sh): the theme is a Short's size with the 1.5 s bumper (stories 43, 45),
# every composition takes its size from it, and each local Shot type has a composition and fixture props
v=$repo/video
[ "$(jq -c '[.width, .height, .bumper_s, .font, .mono]' "$v/theme.json")" = '[1080,1920,1.5,"Inter","JetBrains Mono"]' ] || fail "theme is not the Short format"
grep -q 'width={theme.width}' "$v/src/Root.tsx" && grep -q 'height={theme.height}' "$v/src/Root.tsx" || fail "a composition's size is not the theme's"
for name in TitleCard Code Terminal Diagram StatCard SourceTag; do
  [ -f "$v/fixtures/$name.json" ] && grep -q "\[\"$name\", $name," "$v/src/Root.tsx" || fail "no composition or fixture for $name"
done
echo "shots_test: ok"
