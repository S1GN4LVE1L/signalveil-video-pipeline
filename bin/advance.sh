#!/usr/bin/env bash
# The sv-advance timer's run (issue #12; plans/issue-12-schedule.md): each step once, in order, through stage.sh. One failing
# step doesn't stop the later ones; a step not in bin/ yet is skipped. While a run holds $SV_STATE_DIR/advance.lock, another
# does nothing. Env: see lib/svdb.py.
set -uo pipefail
bin=$(cd "$(dirname "$0")" && pwd)
state=${SV_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/signalveil}  # as lib/svdb.py
mkdir -p "$state"
exec 9> "$state/advance.lock"
flock -n 9 || { echo "advance: a run is still going; this one does nothing" >&2; exit 0; }
bad=0
for step in reconcile.py scripts.py voice.py shots.py check.py assemble.py gate2.py distribute.py; do
  [ -x "$bin/$step" ] || { echo "advance: $step not in bin/ yet; skipped" >&2; continue; }
  "$bin/stage.sh" "$step" || bad=1
done
exit $bad
