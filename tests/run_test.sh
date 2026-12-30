#!/usr/bin/env bash
# bin/run.sh (LangGraph) over a throwaway Vault and DB: the real reconcile.py, and stand-ins for the other steps that only move the
# Video. It stops at each decision, goes no further without it, and goes on after being killed. Skipped without LangGraph.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
export SV_LANGGRAPH=${SV_LANGGRAPH:-$HOME/.local/share/signalveil/langgraph/bin/python}
[ -x "$SV_LANGGRAPH" ] || { [ -n "${CI:-}" ] && { echo "FAIL: no LangGraph; CI runs bin/install-langgraph.sh"; exit 1; }; echo "run_test: skipped, run bin/install-langgraph.sh"; exit 0; }
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL: $*"; exit 1; }
export T=$t REPO=$repo VAULT=$t/vault SV_STATE_DIR=$t/state SV_MEDIA_DIR=$t/media SV_NOTIFY=true SV_TODAY=2026-12-28 SV_BIN=$t/bin PYTHONDONTWRITEBYTECODE=1
q=$VAULT/VideoQueue s=demo-abc123
mkdir -p "$q/pending" "$q/approved" "$SV_BIN"; touch "$t/steps"
cat > "$SV_BIN/stage.sh" <<'S'
#!/usr/bin/env bash
[ "$1" != reconcile.py ] || [ ! -e "$T/unfiled" ] || exit 1
[ "$1" = reconcile.py ] && exec python3 "$REPO/bin/reconcile.py"
echo "${1%.py}" >> "$T/steps"
[ ! -e "$T/stuck" ] || exit 1
python3 "$T/move.py" "${1%.py}"
if [ -e "$T/kill" ]; then rm "$T/kill"; kill -9 $PPID; for _ in $(seq 300); do [ -e "$T/go" ] && break; sleep 0.1; done; echo over >> "$T/child"; fi
S
cat > "$t/move.py" <<'P'
import os, pathlib, sys
sys.path.insert(0, os.environ["REPO"] + "/lib")
from svdb import connect
db, slug, step = connect(), "demo-abc123", sys.argv[1]
state = db.execute("SELECT state FROM videos").fetchone()[0]
if step == "voice":
    db.execute("INSERT INTO voiceovers (slug, provider, voice, file) VALUES (?, 'kokoro', 'af_heart', 'x')", (slug,))
elif step == "gate2":
    db.execute("INSERT INTO packaging (slug, title, thumbnail, publish_at) VALUES (?, 'A title', '', '')", (slug,))
    f = next(pathlib.Path(os.environ["VAULT"]).glob("VideoQueue/*/*.md"))
    f.write_text(f.read_text().replace("title: Demo", "title: A title\nthumbnail:\npublish_at:"))
else:
    db.execute("UPDATE videos SET state = ?", ({"scripts": "judged", "shots": "stills_pending" if state == "gate1_approved" else "producing",
                                                "check": "checked", "assemble": "gate2_pending", "distribute": "scheduled"}[step],))
P
chmod +x "$SV_BIN/stage.sh"
sql() { sqlite3 "$SV_STATE_DIR/opportunities.db" "$1"; }
run() { "$repo/bin/run.sh" "$s" 2> "$t/err"; }
expect() { [ "$1" = "$2" ] || fail "$3: expected '$2', got '$1' $(tail -3 "$t/err")"; }
approve() { mv "$q"/*/"$s.md" "$t/moved.md"; mv "$t/moved.md" "$q/approved/$s.md"; }
steps() { tr '\n' ' ' < "$t/steps"; }
python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import svdb; svdb.connect()' "$repo/lib"
sql "INSERT INTO videos (slug, state) VALUES ('$s', 'proposed')"
printf -- '---\ntitle: Demo\nstate: proposed\n---\n# Demo\n' > "$q/pending/$s.md"

"$repo/bin/run.sh" no-such-video > /dev/null 2>&1 && fail "ran an unknown Video"
expect "$("$repo/bin/run.sh")" "$s: proposed, waiting for your pick" "the list"
expect "$(run)" "$s: waiting for your pick" "a new Video"
expect "$(run)" "$s: waiting for your pick" "run again with no pick"
expect "$(steps)" "" "steps run before the pick"
# the Founder's moves could not be read: no step may run on what the DB said before them
approve; touch "$t/unfiled"
run > /dev/null && fail "went on although reconcile failed"
grep -q 'run: reconcile.py failed' "$t/err" || fail "no reason given for the failed reconcile: $(tail -3 "$t/err")"
expect "$(steps)" "" "steps run after a failed reconcile"
rm "$t/unfiled"; expect "$(run)" "$s: waiting for Gate 1" "picked"
expect "$(run)" "$s: waiting for Gate 1" "run again with no approval"
expect "$(steps)" "scripts " "steps run before Gate 1"
# killed inside a step: the lock stays with the step until it ends, then the run goes on from the DB's state
approve; touch "$t/kill"
code=0; run > /dev/null || code=$?
expect "$code" 137 "killed inside voice"
run > /dev/null && fail "ran while the killed run's step was still going"
grep -q 'another run is still going' "$t/err" || fail "no reason given while locked: $(cat "$t/err")"
touch "$t/go"; for _ in $(seq 100); do [ -s "$t/child" ] && break; sleep 0.1; done; sleep 0.2
expect "$(run)" "$s: waiting for Stills approval" "after the kill"
expect "$(steps)" "scripts voice shots " "voice made once although its run was killed"
# a step that fails or moves nothing stops the run: it is not repeated until the Founder runs it again
approve; touch "$t/stuck"
expect "$(run)" "$s: waiting for a fix: its last step did not move it, see Attention" "a stuck step"
expect "$(steps)" "scripts voice shots shots " "a stuck step run once"
rm "$t/stuck"; expect "$(run)" "$s: waiting for Gate 2" "fixed"
expect "$(run)" "$s: waiting for Gate 2" "run again at Gate 2"
approve; expect "$(run)" "$s: scheduled" "approved at Gate 2"
expect "$(steps)" "scripts voice shots shots shots check assemble gate2 distribute " "every step, in order"
expect "$(run)" "$s: scheduled" "run again when it is over"
expect "$(sql "SELECT publish_at = '' FROM packaging")" 1 "an empty publish_at"
# a Held Video says why
sql "UPDATE videos SET state = 'flagged', hold = 'its sources disagree', folder = 'flagged'"
mkdir -p "$q/flagged"; mv "$q"/*/"$s.md" "$t/moved.md"; mv "$t/moved.md" "$q/flagged/$s.md"
expect "$(run)" "$s: waiting for you: it is Held (its sources disagree)" "Held"
# a state no step writes or takes stops the run with a reason
sql "UPDATE videos SET state = 'assembled', hold = NULL"
expect "$("$repo/bin/run.sh")" "$s: assembled, waiting for a fix: no step takes an assembled Video" "the list with an assembled Video"
expect "$(run)" "$s: waiting for a fix: no step takes an assembled Video" "assembled"
echo "run_test: ok"
