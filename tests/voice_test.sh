#!/usr/bin/env bash
# voice.py (vidIQ voiceover, Kokoro draft and fallback) against a throwaway Vault, DB, media folder, fake claude, curl and kokoro.
# The real bin/sv-claude runs, so the voice worker's input-re and approval gate are part of every run.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL: $*"; exit 1; }
export CLAUDE=$t/bin/claude VAULT=$t/vault SV_STATE_DIR=$t/state SV_CONFIG_DIR=$t/cfg SV_MEDIA_DIR=$t/media SV_TODAY=2026-03-09 \
  SV_NOTIFY=$t/notify SV_KOKORO=$t/bin/kokoro PATH=$t/bin:$PATH SV_RESOLVE='*=93.184.215.14 intranet.example.net=10.0.0.5'
mkdir -p "$t/bin" "$VAULT/VideoQueue/approved"; mkdir -m 700 "$SV_CONFIG_DIR"
printf '#!/bin/sh\n' > "$t/notify"; chmod +x "$t/notify"
q=$VAULT/VideoQueue river=SAz9YHcvj6GT2YYXdXww
sql() { sqlite3 "$SV_STATE_DIR/opportunities.db" "$1"; }

# fake claude: the balance worker answers the next number in $t/balances (the last one repeats; "unknown" if empty);
# the voice worker logs its stdin to $t/voice.<n> and replies $FAKE_VOICE, exiting ${FAKE_VOICE_EXIT:-0}
cat > "$t/bin/claude" <<EOF
#!/bin/sh
case "\$*" in
  *agents/balance.json*)
    n=\$(( \$(cat "$t/balance-calls" 2>/dev/null || echo 0) + 1 )); echo \$n > "$t/balance-calls"
    sed -n "\$n{p;q}" "$t/balances" | grep . || tail -1 "$t/balances" 2>/dev/null | grep . || echo unknown ;;
  *agents/voice.json*)
    n=\$(( \$(cat "$t/voice-calls" 2>/dev/null || echo 0) + 1 )); echo \$n > "$t/voice-calls"
    cat > "$t/voice.\$n"
    printf '%s\n' "\${FAKE_VOICE:-{\"audio_url\": \"https://cdn.vidiq.example/a.mp3\", \"duration_s\": 44, \"characters\": 120\}}"
    exit \${FAKE_VOICE_EXIT:-0} ;;
  *) echo "unexpected worker: \$*" >&2; exit 9 ;;
esac
EOF
# fake curl: only a fetch pinned to the address the SSRF guard checked gets the fake MP3; the big one is over the cap
cat > "$t/bin/curl" <<EOF
#!/bin/sh
cfg=\$(cat); url=\$(printf '%s\n' "\$cfg" | sed -n 's/^url = "\(.*\)"\$/\1/p'); echo "\$url" >> "$t/http.log"
host=\${url#*://}; host=\${host%%/*}
printf '%s\n' "\$cfg" | grep -qx "resolve = \"\$host:443:93.184.215.14\"" || exit 7
case "\$url" in
  https://cdn.vidiq.example/a.mp3|http://cdn.vidiq.example/a.mp3) printf 'ID3fake-mp3' ;;
  https://cdn.vidiq.example/big.mp3) head -c 3000000 /dev/zero ;;
  *) exit 22 ;;
esac
EOF
# fake kokoro: kokoro -m <voice> -o <wav> -i <txt>; logs its args and input, writes a fake WAV naming the voice
cat > "$t/bin/kokoro" <<EOF
#!/bin/sh
echo "\$*" >> "$t/kokoro.log"; [ -z "\$FAKE_KOKORO_SLEEP" ] || sleep "\$FAKE_KOKORO_SLEEP"
[ -z "\$FAKE_KOKORO_FAIL" ] || { printf 'Warning: %0400d\\nerror: the real reason\\n' 0 >&2; exit 2; }
while [ \$# -gt 0 ]; do case "\$1" in -m) v=\$2; shift 2 ;; -o) o=\$2; shift 2 ;; -i) i=\$2; shift 2 ;; *) shift ;; esac; done
cat "\$i" > "$t/kokoro-in"; printf 'RIFFfake-%s' "\$v" > "\$o"
EOF
chmod +x "$t/bin/claude" "$t/bin/curl" "$t/bin/kokoro"
(cd "$repo" && python3 -c 'import sys; sys.path.insert(0, "lib"); import svdb; svdb.connect()')

jq '.voice.provider = "vidiq"' "$repo/config/scoring.json" > "$t/scoring.json"; export SV_SCORING=$t/scoring.json  # vidIQ first; the repo's own choice is tested last

narration='Version 2.1 of the MCP file server stops handing tokens to every client that connects.'
# video <slug> <state> [narration]: a Video with its Script (Gate 1-approved Videos have their file in approved/)
video() {
  local s=$1 st=$2 n=${3:-$narration}
  sql "INSERT INTO opportunities (opp_id, record, state, first_seen, updated_at) VALUES ('opp-$s', '{\"working_title\": \"$s\"}', 'Scored', '2026-03-09', '2026-03-09');
       INSERT INTO videos (slug, state, folder, opp_id) VALUES ('$s', '$st', 'approved', 'opp-$s');
       INSERT INTO scripts (slug, script) VALUES ('$s', json_object('hook', 'MCP leaked tokens', 'narration', '$n', 'claims', json('[]')))"
  printf -- '---\ntitle: %s\nstate: %s\n---\n# %s\n' "$s" "$st" "$s" > "$q/approved/$s.md"
}
run() { (cd "$repo" && bin/voice.py "$@") 2> "$t/err" || { cat "$t/err"; fail "voice.py $* exited non-zero"; }; }
calls() { cat "$t/$1-calls" 2>/dev/null || echo 0; }
vo() { sql "SELECT $2 FROM voiceovers WHERE slug = '$1'"; }
credits() { sql "SELECT coalesce(sum(n), 0) FROM api_calls WHERE api = 'vidiq_credits'"; }

# --- 1. a Gate 1-approved Script gets a vidIQ voiceover file, and its credits are logged
printf '400\n372\n' > "$t/balances"
video ok gate1_approved
run
[ "$(cat "$SV_MEDIA_DIR/ok/narration.mp3")" = ID3fake-mp3 ] || fail "vidIQ MP3 not stored in the media folder"
[ "$(vo ok provider),$(vo ok voice),$(vo ok credits)" = "vidiq,$river,28" ] || fail "voiceover row wrong: $(vo ok 'provider, voice, credits')"
[ "$(vo ok file)" = "$SV_MEDIA_DIR/ok/narration.mp3" ] || fail "voiceover file not recorded"
[ -z "$(vo ok fallback)" ] || fail "vidIQ voiceover has a fallback reason"
[ "$(credits)" = 28 ] || fail "vidIQ credits not logged: $(credits)"
grep -qx 'voice_provider: vidiq' "$q/approved/ok.md" || fail "voice_provider not in the Script file"
[ "$(sql "SELECT state FROM videos WHERE slug = 'ok'")" = gate1_approved ] || fail "voiceover changed the Video's state"
ls "$VAULT/VideoQueue/approved" | grep -qv '\.md$' && fail "media written into the Vault"
run; [ "$(calls voice)" = 1 ] || fail "a Video with a voiceover was voiced again"
# the charge booked is what the balance actually dropped by
printf '400\n390\n' > "$t/balances"; rm -f "$t/balance-calls"; video cheap gate1_approved; run
[ "$(vo cheap credits)" = 10 ] && [ "$(credits)" = 38 ] || fail "actual charge not booked: $(vo cheap credits), total $(credits)"
# a balance that rose during the call (a top-up) is a charge of 0, never a negative one
sql "DELETE FROM api_calls"; printf '400\n450\n' > "$t/balances"; rm -f "$t/balance-calls"; video topup gate1_approved; run
[ "$(vo topup provider)" = vidiq ] || fail "top-up case did not reach vidIQ"
[ "$(vo topup credits)" = 0 ] && [ "$(credits)" = 0 ] || fail "a top-up was booked as a negative charge: $(vo topup credits), total $(credits)"

# --- 2. a forced vidIQ failure, the daily cap or the credit floor gives a Kokoro voiceover, recorded with why
kokoro_ok() {  # <slug> <reason pattern>
  [ "$(cat "$SV_MEDIA_DIR/$1/narration.wav")" = RIFFfake-af_heart ] || fail "$1: no Kokoro voiceover"
  [ "$(vo "$1" provider),$(vo "$1" voice),$(vo "$1" credits)" = "kokoro,af_heart,0" ] || fail "$1: row wrong: $(vo "$1" 'provider, voice, credits')"
  vo "$1" fallback | grep -q "$2" || fail "$1: fallback reason '$(vo "$1" fallback)' lacks '$2'"
  grep -qx 'voice_provider: kokoro' "$q/approved/$1.md" || fail "$1: voice_provider kokoro not in the Script file"
  [ "$(cat "$t/kokoro-in")" = "MCP leaked tokens $narration" ] || fail "$1: Kokoro did not read the approved hook and narration"
}
sql "DELETE FROM api_calls"  # a new day's ledger
printf '400\n400\n' > "$t/balances"; rm -f "$t/balance-calls"; video failed gate1_approved; vc=$(calls voice); before=$(credits)
FAKE_VOICE_EXIT=1 run
kokoro_ok failed 'vidIQ voiceover failed'
[ "$(calls voice)" = $((vc + 1)) ] || fail "vidIQ not tried before the fallback"
[ "$(credits)" = "$before" ] || fail "a failed (refunded) call kept its reservation: $(credits)"
# a reply that is not the promised JSON, or names a non-https, private or oversized MP3, falls back too
for r in 'sorry' '{"audio_url": "http://cdn.vidiq.example/a.mp3"}' '{"audio_url": "https://intranet.example.net/a.mp3"}' \
         '{"audio_url": "https://cdn.vidiq.example/big.mp3"}' '{"error": "quota"}'; do
  i=$(( ${i:-0} + 1 )); rm -f "$t/balance-calls"; : > "$t/http.log"; video "bad-$i" gate1_approved
  FAKE_VOICE=$r run
  kokoro_ok "bad-$i" 'vidIQ voiceover failed'
  [ -e "$SV_MEDIA_DIR/bad-$i/narration.mp3" ] && fail "reply $r: an MP3 was kept"
  grep -q intranet "$t/http.log" && fail "reply $r: fetched a private address"
done
# the daily cap: 50 of 60 already used, the next call is estimated at 28
sql "UPDATE api_calls SET n = 50 WHERE api = 'vidiq_credits'"; vc=$(calls voice); bc=$(calls balance)
video capped gate1_approved; run
kokoro_ok capped 'daily cap'
[ "$(calls voice),$(calls balance)" = "$vc,$bc" ] || fail "vidIQ or the balance asked past the daily cap"
sql "UPDATE api_calls SET n = 0 WHERE api = 'vidiq_credits'"
# the credit floor: 310 - 28 is below 300; an unreadable balance fails closed the same way
printf '310\n' > "$t/balances"; rm -f "$t/balance-calls"; vc=$(calls voice); video floor gate1_approved; run
kokoro_ok floor 'credit floor'; [ "$(calls voice)" = "$vc" ] || fail "vidIQ called below the credit floor"
: > "$t/balances"; rm -f "$t/balance-calls"; video nobal gate1_approved; run
kokoro_ok nobal 'balance unknown'; [ "$(calls voice)" = "$vc" ] || fail "vidIQ called with an unknown balance"
[ "$(credits)" = 0 ] || fail "credits reserved without a call: $(credits)"
# a narration with [bracketed] words (vidIQ audio tags) is refused by the voice worker's input rule: Kokoro reads it
printf '400\n400\n' > "$t/balances"; rm -f "$t/balance-calls"; video tags gate1_approved 'It [laughs] leaked tokens.'; run
[ "$(vo tags provider)" = kokoro ] || fail "bracketed narration sent to vidIQ"
[ "$(calls voice)" = "$vc" ] || fail "bracketed narration reached the voice worker"
# so does one with a line break or braces; neither costs a balance call or a reservation
bc=$(calls balance); before=$(credits)
video nl gate1_approved "Line one.
Line two."; video braces gate1_approved 'Tokens {all of them} leaked.'; run
for s in tags nl braces; do vo "$s" fallback | grep -q "can't take" || fail "$s: reason not given: $(vo "$s" fallback)"; done
[ "$(calls voice),$(calls balance),$(credits)" = "$vc,$bc,$before" ] || fail "unsayable narration asked vidIQ or reserved credits"
# a fenced or chatty reply still yields the MP3 vidIQ charged for
printf '400\n372\n' > "$t/balances"; rm -f "$t/balance-calls"; video fenced gate1_approved
FAKE_VOICE='Here it is:
```json
{"audio_url": "https://cdn.vidiq.example/a.mp3", "duration_s": 44}
```' run
[ "$(vo fenced provider)" = vidiq ] || fail "a fenced reply was not used"
# vidIQ charged but its MP3 was unusable: Kokoro is the voice, and the charge is still on the Video
sql "DELETE FROM api_calls"; printf '400\n372\n' > "$t/balances"; rm -f "$t/balance-calls"; video charged gate1_approved
FAKE_VOICE='{"audio_url": "https://cdn.vidiq.example/big.mp3"}' run
[ "$(vo charged provider),$(vo charged credits)" = "kokoro,28" ] || fail "charge for an unusable MP3 lost: $(vo charged 'provider, credits')"
sql "DELETE FROM api_calls"

# --- 3. a draft run uses Kokoro only and spends no credits
printf '400\n' > "$t/balances"; video draft gate1_approved; vc=$(calls voice); bc=$(calls balance); before=$(credits)
run --draft draft
[ "$(cat "$SV_MEDIA_DIR/draft/draft.wav")" = RIFFfake-af_heart ] || fail "draft.wav not rendered"
[ "$(cat "$t/kokoro-in")" = "MCP leaked tokens $narration" ] || fail "draft did not read the approved hook and narration"
[ "$(calls voice),$(calls balance),$(credits)" = "$vc,$bc,$before" ] || fail "draft run called vidIQ or spent credits"
[ -z "$(vo draft provider)" ] || fail "draft run recorded a final voiceover"
[ -e "$SV_MEDIA_DIR/draft/narration.wav" ] && fail "draft run wrote the final voiceover"
video unapproved judged
(cd "$repo" && bin/voice.py --draft unapproved) 2>/dev/null && fail "draft made for a Video not past Gate 1"
[ -e "$SV_MEDIA_DIR/unapproved" ] && fail "draft wrote media for a Video not past Gate 1"

# --- 4. the voice worker's only input is the approved Script's hook and narration (#44)
printf 'voice %s\n%s\n' "$river" "MCP leaked tokens $narration" | cmp -s - "$t/voice.1" || fail "voice worker input is not exactly the voice and narration: $(cat "$t/voice.1")"
for st in approved judged flagged; do video "st-$st" "$st" "Not past Gate 1 while $st."; done
printf '400\n372\n' > "$t/balances"; rm -f "$t/balance-calls"; run
grep -l 'Not past Gate 1' "$t"/voice.* && fail "a Video not past Gate 1 reached the voice worker"
[ -z "$(sql "SELECT slug FROM voiceovers WHERE slug LIKE 'st-%'")" ] || fail "a Video not past Gate 1 got a voiceover"

# --- a Script without a narration is put in Attention; the other Videos are still voiced
sql "INSERT INTO opportunities (opp_id, record, state, first_seen, updated_at) VALUES ('opp-broken', '{}', 'Scored', '2026-03-09', '2026-03-09');
     INSERT INTO videos (slug, state, folder, opp_id) VALUES ('broken', 'gate1_approved', 'approved', 'opp-broken');
     INSERT INTO scripts (slug, script) VALUES ('broken', '{\"hook\": \"x\"}')"
printf '310\n' > "$t/balances"; rm -f "$t/balance-calls"; video after-broken gate1_approved; run
[ "$(vo after-broken provider)" = kokoro ] || fail "a broken Script stopped the run"
[ -n "$(sql "SELECT 1 FROM attention WHERE slug = 'VOICE-broken' AND resolved_at IS NULL")" ] || fail "broken Script not in Attention"
sql "DELETE FROM videos WHERE slug = 'broken'"
# a Kokoro that hangs is stopped and treated as failed
video hang gate1_approved; FAKE_KOKORO_SLEEP=5 SV_KOKORO_TIMEOUT=1 run
[ -z "$(vo hang provider)" ] && [ -n "$(sql "SELECT 1 FROM attention WHERE slug = 'VOICE-hang' AND resolved_at IS NULL")" ] || fail "hung Kokoro not stopped"
run; [ "$(vo hang provider)" = kokoro ] || fail "hung Kokoro not retried"

# a failed Kokoro's log line ends with the end of its stderr, where the real error is, not its leading warnings
video loud gate1_approved; FAKE_KOKORO_FAIL=1 run
grep -q 'Kokoro exited 2: .*error: the real reason' "$t/err" || fail "Kokoro's real error not logged: $(cat "$t/err")"
sql "DELETE FROM videos WHERE slug = 'loud'"

# --- Kokoro missing: no voiceover, Attention until it works, then resolved
printf '310\n' > "$t/balances"; rm -f "$t/balance-calls"; video nokokoro gate1_approved
SV_KOKORO=$t/missing run
[ -z "$(vo nokokoro provider)" ] || fail "a voiceover recorded without a file"
sql "SELECT message FROM attention WHERE slug = 'VOICE-nokokoro' AND resolved_at IS NULL" | grep -q 'voiceover failed' \
  || fail "Kokoro failure not in Attention"
(cd "$repo" && bin/reconcile.py) 2>/dev/null
[ -n "$(sql "SELECT 1 FROM attention WHERE slug = 'VOICE-nokokoro' AND resolved_at IS NULL")" ] || fail "reconcile resolved the voice Attention"
run
[ "$(vo nokokoro provider)" = kokoro ] || fail "Kokoro not retried on the next run"
[ -z "$(sql "SELECT 1 FROM attention WHERE slug = 'VOICE-nokokoro' AND resolved_at IS NULL")" ] || fail "voice Attention not resolved"

# --- the repo's own setting: Kokoro by choice, with vidIQ never asked although it has the credits
printf '4000\n' > "$t/balances"; b=$(calls balance) v=$(calls voice); video chosen gate1_approved
SV_SCORING=$repo/config/scoring.json run
[ "$(vo chosen provider),$(vo chosen voice)" = "kokoro,af_heart" ] || fail "the chosen voice is not Kokoro: $(vo chosen 'provider, voice')"
[ "$(calls balance),$(calls voice)" = "$b,$v" ] || fail "vidIQ asked although Kokoro is the choice"
vo chosen fallback | grep -q 'chosen voice' || fail "no reason recorded for Kokoro: $(vo chosen fallback)"
echo "voice_test: ok"
