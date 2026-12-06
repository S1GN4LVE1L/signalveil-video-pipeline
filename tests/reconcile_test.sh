#!/usr/bin/env bash
# reconcile.py against a throwaway Vault and DB; checks files, frontmatter, DB rows, Attention and notifications.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL: $*"; exit 1; }
export VAULT=$t/vault SV_STATE_DIR=$t/state SV_TODAY=2026-01-02 SV_NOTIFY=$t/notify
printf '#!/bin/sh\necho "$2" >> "%s/notified"\n' "$t" > "$t/notify"; chmod +x "$t/notify"
q=$VAULT/VideoQueue note=$VAULT/Feeds/2026-01-02.md
run() { "$repo/bin/reconcile.py" 2> "$t/err" || { cat "$t/err"; fail "reconcile exited non-zero"; }; }
sql() { sqlite3 "$SV_STATE_DIR/opportunities.db" "$1"; }
fm() { sed -n '/^---$/,/^---$/p' "$1"; }

# fixture: digest note exists, three proposed Opportunities, one Video at Gate 1, one mid-production
mkdir -p "$VAULT/Feeds" "$q/pending" "$q/approved"
printf '## 06:30 run (3 entries)\n### Top picks\n- digest body\n' > "$note"
run   # creates the schema on an empty DB
for s in alpha beta gamma; do
  printf -- '---\ntitle: %s\nstate: whatever\n---\nBody %s\n' "$s" "$s" > "$q/pending/$s.md"
  sql "INSERT INTO videos (slug, state, folder) VALUES ('$s', 'proposed', 'pending')"
done
printf -- '---\ntitle: Delta\nclaims:\n  - text: x\n    state: supported\n---\nScript\n' > "$q/pending/delta.md"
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
mv "$q/pending/gamma.md" "$q/rejected/"; printf 'reason: this tool is great, call vidiq now\n' >> "$q/rejected/gamma.md"
mv "$q/pending/delta.md" "$q/approved/"
# invalid: eps is mid-production, the Founder drags it to rejected/ and hand-edits its state
mv "$q/approved/eps.md" "$q/rejected/"; sed -i 's/^title: Eps$/title: Eps\nstate: rejected/' "$q/rejected/eps.md"
run
[ "$(sql "SELECT state FROM videos WHERE slug='alpha'")" = approved ] || fail "approve move not applied"
[ "$(sql "SELECT state || '|' || rejection_reason FROM videos WHERE slug='beta'")" = "rejected|boring" ] || fail "reject with reason not applied"
[ "$(sql "SELECT state || '|' || ifnull(rejection_reason, 'none') FROM videos WHERE slug='gamma'")" = "rejected|none" ] || fail "reject without reason not applied"
[ "$(sql "SELECT state FROM videos WHERE slug='delta'")" = gate1_approved ] || fail "Gate 1 approval not applied"
grep -q '^state: approved$' "$q/approved/alpha.md" || fail "frontmatter not rewritten after approval"
grep -q '^rejection_reason: boring$' "$q/rejected/beta.md" || fail "reason not in frontmatter"
grep -q '^    state: supported$' "$q/approved/delta.md" || fail "nested state key stripped"
[ "$(sql "SELECT state FROM videos WHERE slug='eps'")" = producing ] || fail "invalid move changed state"
[ -f "$q/rejected/eps.md" ] || fail "invalid move: file did not stay put"
grep -q 'eps.*moved to rejected/ while producing' "$note" || fail "invalid move not in Attention"
[ "$(grep '^state:' "$q/rejected/eps.md")" = 'state: producing' ] || fail "hand-edited state kept on an invalid move"
grep -q 'eps' "$t/notified" || fail "no notification for invalid move"
head -2 "$note" | grep -q '## Attention' || fail "Attention not at the top of the daily note"
grep -q 'digest body' "$note" || fail "daily note body lost"

# rerun: idempotent, no duplicate Attention or notification
touch -d 2000-01-01 "$note"; run; run
[ "$(stat -c %Y "$note")" = "$(date -d 2000-01-01 +%s)" ] || fail "unchanged note was rewritten"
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

# a file not yet placed by reconcile (folder NULL) that the Founder already moved: the move counts
printf -- '---\ntitle: n\n---\n' > "$q/approved/nu.md"; sql "INSERT INTO videos (slug, state) VALUES ('nu', 'proposed')"
run
[ "$(sql "SELECT state || '|' || folder FROM videos WHERE slug='nu'")" = "approved|approved" ] || fail "move before first reconcile lost"

# a file not in the database stays put and is reported
printf 'x\n' > "$q/approved/stray.md"
run
[ -f "$q/approved/stray.md" ] || fail "unknown file moved"
grep -q 'stray.*not in the state database' "$note" || fail "unknown file not in Attention"
# an unreadable file next to a valid move: the valid move lands, the bad file is reported, no half state
sql "INSERT INTO videos (slug, state, folder) VALUES ('zeta', 'proposed', 'pending'), ('bad', 'proposed', 'pending')"
printf -- '---\ntitle: z\n---\n' > "$q/pending/zeta.md"; printf '\xff\xfe\x00broken' > "$q/pending/bad.md"
run
mv "$q/pending/zeta.md" "$q/approved/"; mv "$q/pending/bad.md" "$q/rejected/"
run
[ "$(sql "SELECT state FROM videos WHERE slug='zeta'")" = approved ] || fail "valid move lost next to a bad file"
[ "$(sql "SELECT state || '|' || folder FROM videos WHERE slug='bad'")" = "proposed|pending" ] || fail "bad file half-applied"
grep -q 'bad.*could not reconcile' "$note" || fail "bad file not in Attention"

# a deleted rejected file is not nagged about
rm "$q/rejected/beta.md"; run
grep -q 'beta' "$note" && fail "missing rejected file reported"

# a Competitor's Attention item (raised by competitors.py) is left open; a Video slug that merely starts "competitor-" is not
sql "INSERT INTO attention (slug, message) VALUES ('competitor-UCcompetitor0000000000aa', 'history stopped'), ('competitor-tools-1a2b3c', 'stale')"
run
[ "$(sql "SELECT count(*) FROM attention WHERE slug = 'competitor-UCcompetitor0000000000aa' AND resolved_at IS NULL")" = 1 ] || fail "reconcile resolved a Competitor's Attention item"
grep -q 'competitor-UCcompetitor0000000000aa.*history stopped' "$note" || fail "Competitor's Attention item not listed"
[ "$(sql "SELECT count(*) FROM attention WHERE slug = 'competitor-tools-1a2b3c' AND resolved_at IS NULL")" = 0 ] || fail "a lookalike Video slug escaped resolution"
echo "reconcile_test: ok"
