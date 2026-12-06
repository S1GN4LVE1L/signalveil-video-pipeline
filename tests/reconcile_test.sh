#!/usr/bin/env bash
# reconcile.py against a throwaway Vault and DB; checks files, frontmatter, DB rows, Attention and notifications.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL: $*"; exit 1; }
export VAULT=$t/vault SV_DB=$t/state.db SV_TODAY=2026-01-02 SV_NOTIFY=$t/notify
printf '#!/bin/sh\necho "$2" >> "%s/notified"\n' "$t" > "$t/notify"; chmod +x "$t/notify"
q=$VAULT/VideoQueue note=$VAULT/Feeds/2026-01-02.md
run() { "$repo/bin/reconcile.py" 2> "$t/err" || { cat "$t/err"; fail "reconcile exited non-zero"; }; }
sql() { sqlite3 "$SV_DB" "$1"; }
fm() { sed -n '/^---$/,/^---$/p' "$1"; }

# fixture: digest note exists, three proposed Opportunities, one Video at Gate 1, one mid-production
mkdir -p "$VAULT/Feeds" "$q/pending" "$q/approved"
printf '## 06:30 run (3 entries)\n### Top picks\n- digest body\n' > "$note"
run   # creates the schema on an empty DB
for s in alpha beta gamma; do
  printf -- '---\ntitle: %s\nstate: whatever\n---\nBody %s\n' "$s" "$s" > "$q/pending/$s.md"
  sql "INSERT INTO videos (slug, state, folder) VALUES ('$s', 'proposed', 'pending')"
done
printf -- '---\ntitle: Delta\n---\nScript\n' > "$q/pending/delta.md"
sql "INSERT INTO videos (slug, state, folder) VALUES ('delta', 'judged', 'pending')"
printf -- '---\ntitle: Eps\n---\n' > "$q/approved/eps.md"
sql "INSERT INTO videos (slug, state, folder) VALUES ('eps', 'producing', 'approved')"
run
grep -q '^state: proposed$' "$q/pending/alpha.md" || fail "hand-edited state not overwritten from DB"
[ "$(grep -c '^state:' "$q/pending/alpha.md")" = 1 ] || fail "stale state line kept"
grep -q '^title: alpha$' "$q/pending/alpha.md" || fail "non-state frontmatter lost"
grep -q '^Body alpha$' "$q/pending/alpha.md" || fail "body lost"

# Founder moves: approve alpha, reject beta with a reason, reject gamma without, pass delta at Gate 1
mkdir -p "$q/rejected"
mv "$q/pending/alpha.md" "$q/approved/"
mv "$q/pending/beta.md" "$q/rejected/"; printf 'reason: boring\n' >> "$q/rejected/beta.md"
mv "$q/pending/gamma.md" "$q/rejected/"
mv "$q/pending/delta.md" "$q/approved/"
# invalid: eps is mid-production, the Founder drags it to rejected/
mv "$q/approved/eps.md" "$q/rejected/"
run
[ "$(sql "SELECT state FROM videos WHERE slug='alpha'")" = approved ] || fail "approve move not applied"
[ "$(sql "SELECT state || '|' || rejection_reason FROM videos WHERE slug='beta'")" = "rejected|boring" ] || fail "reject with reason not applied"
[ "$(sql "SELECT state || '|' || ifnull(rejection_reason, 'none') FROM videos WHERE slug='gamma'")" = "rejected|none" ] || fail "reject without reason not applied"
[ "$(sql "SELECT state FROM videos WHERE slug='delta'")" = gate1_approved ] || fail "Gate 1 approval not applied"
grep -q '^state: approved$' "$q/approved/alpha.md" || fail "frontmatter not rewritten after approval"
grep -q '^rejection_reason: boring$' "$q/rejected/beta.md" || fail "reason not in frontmatter"
[ "$(sql "SELECT state FROM videos WHERE slug='eps'")" = producing ] || fail "invalid move changed state"
[ -f "$q/rejected/eps.md" ] || fail "invalid move: file did not stay put"
grep -q 'eps.*moved to rejected/ while producing' "$note" || fail "invalid move not in Attention"
grep -q 'eps' "$t/notified" || fail "no notification for invalid move"
head -2 "$note" | grep -q '## Attention' || fail "Attention not at the top of the daily note"
grep -q 'digest body' "$note" || fail "daily note body lost"

# rerun: idempotent, no duplicate Attention or notification
run; run
[ "$(grep -c 'eps' "$t/notified")" = 1 ] || fail "notification repeated"
[ "$(grep -c '^## Attention' "$note")" = 1 ] || fail "Attention section duplicated"
[ "$(sql "SELECT count(*) FROM attention WHERE resolved_at IS NULL")" = 1 ] || fail "Attention item duplicated"

# a worker advances a state: reconcile moves the file, and that is not taken as a Founder move
sql "UPDATE videos SET state='gate2_pending' WHERE slug='alpha'"
run
[ -f "$q/ready/alpha.md" ] || fail "worker state change did not move file to ready/"
grep -q 'alpha.*waiting for Gate 2' "$note" || fail "Gate 2 wait not listed"

# the Founder fixes the invalid move: Attention item resolves
mv "$q/rejected/eps.md" "$q/approved/"
run
grep -q 'eps' "$note" && fail "resolved Attention item still listed"
[ "$(sql "SELECT count(*) FROM attention WHERE resolved_at IS NULL")" = 0 ] || fail "Attention not resolved"

# a file with no record stays put and is reported
printf 'x\n' > "$q/approved/stray.md"
run
[ -f "$q/approved/stray.md" ] || fail "unknown file moved"
grep -q 'stray.*no record' "$note" || fail "unknown file not in Attention"
echo "reconcile_test: ok"
