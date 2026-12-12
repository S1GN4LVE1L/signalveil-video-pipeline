#!/usr/bin/env bash
# Runs one pipeline step from bin/ (issue #12; plans/issue-12-schedule.md). Usage: stage.sh <command in bin/>
# A non-zero exit is tried once more; failing again opens one STAGE-<name> Attention item (kept current, resolved on the
# next success) and runs $SV_NOTIFY (default notify-send) when the item is new, then exits 1. Each try is a stage_runs row.
# Env: see lib/svdb.py, SV_NOTIFY.
set -uo pipefail
bin=$(cd "$(dirname "$0")" && pwd)
cmd=${1:?usage: stage.sh <command in bin/>}
name=${cmd%.*}
sql() {  # one statement with ? parameters on opportunities.db (schema applied by svdb.connect); prints each row's first column
  python3 - "$bin/../lib" "$@" <<'PY'
import sys
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
from svdb import connect
for row in connect().execute(sys.argv[2], sys.argv[3:]).fetchall():
    print(row[0])
PY
}
for try in 1 2; do
  id=$(sql "INSERT INTO stage_runs (stage, try) VALUES (?, ?) RETURNING id" "$name" "$try")
  "$bin/$cmd"; code=$?
  sql "UPDATE stage_runs SET ended_at = datetime('now'), exit_code = ? WHERE id = ?" "$code" "$id"
  if [ "$code" = 0 ]; then
    sql "UPDATE attention SET resolved_at = datetime('now') WHERE slug = ? AND resolved_at IS NULL" "STAGE-$name"
    exit 0
  fi
  echo "stage: $cmd exited $code (try $try of 2)" >&2
done
msg="$cmd failed twice (exit $code); it runs again at its next timer. Its log: journalctl --user -u 'sv-*'"
open=$(sql "UPDATE attention SET message = ? WHERE slug = ? AND resolved_at IS NULL RETURNING id" "$msg" "STAGE-$name")
if [ -z "$open" ]; then  # new, or a DB that can't be written: notify either way
  sql "INSERT INTO attention (slug, message) VALUES (?, ?)" "STAGE-$name" "$msg"
  notify=${SV_NOTIFY:-notify-send}
  ! command -v "$notify" > /dev/null || "$notify" "Signalveil: needs attention" "$msg"
fi
echo "attention: $msg" >&2
exit 1
