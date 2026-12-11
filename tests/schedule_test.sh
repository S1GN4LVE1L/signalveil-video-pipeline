#!/usr/bin/env bash
# #12 timers, stage.sh retry, advance.sh, nightly backup and retention, against a throwaway home, DB and media folder.
# Never touches the real systemd: units go to a temp XDG_CONFIG_HOME and systemctl is a fake on PATH.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL: $*"; exit 1; }
export HOME=$t/home XDG_CONFIG_HOME=$t/home/.config VAULT=$t/vault SV_STATE_DIR=$t/state SV_MEDIA_DIR=$t/media \
  SV_TODAY=2026-06-01 SV_NOTIFY=$t/notify PATH=$t/bin:$PATH TZ=XXX-9  # UTC+9: updated_at is UTC, read as local time
mkdir -p "$t/bin" "$HOME"
printf '#!/bin/sh\necho "$2" >> "%s/notified"\n' "$t" > "$t/notify"
printf '#!/bin/sh\necho "$*" >> "%s/systemctl"\n' "$t" > "$t/bin/systemctl"
chmod +x "$t/notify" "$t/bin/systemctl"
sql() { sqlite3 "$SV_STATE_DIR/opportunities.db" "$1"; }

# --- Timers are installed and listed
list=$("$repo/bin/install-timers.sh" --list)
for u in sv-opportunities sv-advance sv-nightly; do grep -q "$XDG_CONFIG_HOME/systemd/user/$u.timer" <<< "$list" || fail "--list lacks $u.timer"; done
grep -q 'OnCalendar=\*-\*-\* 06:45' <<< "$list" || fail "--list lacks the 06:45 schedule"
grep -q 'OnCalendar=\*-\*-\* 07..22:00/15' <<< "$list" && grep -q 'OnCalendar=\*-\*-\* 23:00' <<< "$list" || fail "--list lacks the 15-minute schedule to 23:00"
grep -q 'OnCalendar=\*-\*-\* 03:30' <<< "$list" || fail "--list lacks the nightly schedule"
[ ! -e "$XDG_CONFIG_HOME/systemd" ] && [ ! -e "$t/systemctl" ] || fail "--list installed something"
"$repo/bin/install-timers.sh" > "$t/out"
units=$XDG_CONFIG_HOME/systemd/user
for u in sv-opportunities sv-advance sv-nightly; do [ -f "$units/$u.timer" ] && [ -f "$units/$u.service" ] || fail "$u not installed"; done
grep -qx "ExecStart=$repo/bin/advance.sh" "$units/sv-advance.service" || fail "unit not rendered with the repo path"
grep -qx "ExecStart=$repo/bin/stage.sh feed-opportunities.sh" "$units/sv-opportunities.service" || fail "Opportunities not run through stage.sh"
grep -qx "ExecStart=$repo/bin/stage.sh nightly.py" "$units/sv-nightly.service" || fail "nightly not run through stage.sh"
grep -qx -- '--user enable --now sv-opportunities.timer sv-advance.timer sv-nightly.timer' "$t/systemctl" || fail "timers not enabled"
grep -q -- '--user list-timers' "$t/systemctl" || fail "timers not listed after install"
if command -v systemd-analyze > /dev/null; then
  systemd-analyze --user verify "$units"/sv-* || fail "systemd-analyze verify failed"
  echo "schedule_test: systemd-analyze verify ran"
else
  echo "schedule_test: SKIP systemd-analyze verify (systemd-analyze not installed)"
fi

# --- A forced stage failure retries once, then writes Attention and calls notify-send
# a tree with the real stage.sh, advance.sh, lib and sql next to fake steps; exit.<step> holds a step's exit code
w=$t/tree; mkdir -p "$w/bin"; cp -r "$repo/lib" "$repo/sql" "$w/"; cp "$repo/bin/stage.sh" "$repo/bin/advance.sh" "$w/bin/"
for s in reconcile scripts voice shots check assemble gate2; do
  printf '#!/bin/sh\necho %s >> "%s/ran"\nexit $(cat "%s/exit.%s" 2>/dev/null || echo 0)\n' "$s" "$t" "$t" "$s" > "$w/bin/$s.py"
  chmod +x "$w/bin/$s.py"
done
echo 3 > "$t/exit.voice"
"$w/bin/stage.sh" voice.py 2> "$t/err" && fail "a failing step left stage.sh exiting 0"
[ "$(grep -c voice "$t/ran")" = 2 ] || fail "failing step not run exactly twice"
[ "$(sql "SELECT group_concat(try || ':' || exit_code) FROM stage_runs WHERE stage = 'voice'")" = "1:3,2:3" ] || fail "tries not logged"
[ "$(sql "SELECT count(*) FROM stage_runs WHERE ended_at IS NULL OR started_at IS NULL")" = 0 ] || fail "start or end not logged"
[ "$(sql "SELECT count(*) FROM attention WHERE slug = 'STAGE-voice' AND resolved_at IS NULL")" = 1 ] || fail "no Attention after two failures"
[ "$(grep -c 'voice.py' "$t/notified")" = 1 ] || fail "not notified once"
"$w/bin/stage.sh" voice.py 2> /dev/null && fail "second failure exited 0"
[ "$(sql "SELECT count(*) FROM attention WHERE slug = 'STAGE-voice'")" = 1 ] || fail "Attention item duplicated"
[ "$(grep -c 'voice.py' "$t/notified")" = 1 ] || fail "notified again for an open item"
echo 0 > "$t/exit.voice"; : > "$t/ran"
"$w/bin/stage.sh" voice.py || fail "succeeding step exited non-zero"
[ "$(grep -c voice "$t/ran")" = 1 ] || fail "succeeding step run more than once"
[ "$(sql "SELECT count(*) FROM attention WHERE slug = 'STAGE-voice' AND resolved_at IS NULL")" = 0 ] || fail "Attention not resolved on success"
# a DB that can't be opened still notifies
mkdir -p "$t/broken/opportunities.db"; echo 1 > "$t/exit.check"
SV_STATE_DIR=$t/broken "$w/bin/stage.sh" check.py 2> /dev/null && fail "failing step with a broken DB exited 0"
grep -q 'check.py' "$t/notified" || fail "no notification when the DB can't be written"
echo 0 > "$t/exit.check"
# reconcile leaves STAGE- items to stage.sh
echo 1 > "$t/exit.shots"; "$w/bin/stage.sh" shots.py 2> /dev/null || true
"$repo/bin/reconcile.py" 2> "$t/err" || { cat "$t/err"; fail "reconcile failed"; }
[ "$(sql "SELECT count(*) FROM attention WHERE slug = 'STAGE-shots' AND resolved_at IS NULL")" = 1 ] || fail "reconcile resolved a STAGE- item"
grep -q 'STAGE-shots' "$VAULT/Feeds/$SV_TODAY.md" || fail "STAGE- item not in the daily note's Attention"
# advance: every step in order, a failing one doesn't stop the rest, a missing one is skipped
echo 1 > "$t/exit.voice"; : > "$t/ran"
"$w/bin/advance.sh" 2> "$t/err" && fail "advance exited 0 with a failing step"
[ "$(tr '\n' ' ' < "$t/ran")" = "reconcile scripts voice voice shots shots check assemble gate2 " ] || fail "advance order or retries wrong: $(cat "$t/ran")"
[ "$(sql "SELECT count(*) FROM attention WHERE slug = 'STAGE-distribute'")" = 0 ] || fail "a missing step raised Attention"
grep -q 'distribute.py.*skipped' "$t/err" || fail "missing step not logged"
# a run while one holds the lock does nothing
: > "$t/ran"; n=$(sql "SELECT count(*) FROM stage_runs")
flock "$SV_STATE_DIR/advance.lock" "$w/bin/advance.sh" 2> /dev/null || fail "overlapping advance exited non-zero"
[ ! -s "$t/ran" ] && [ "$(sql "SELECT count(*) FROM stage_runs")" = "$n" ] || fail "advance ran while another held the lock"

# --- Nightly: a backup file appears nightly and only 14 are kept
b=$SV_MEDIA_DIR/backups
python3 -B -c 'import sys; sys.path.insert(0, sys.argv[1]); import svdb; svdb.connect()' "$repo/lib"
# #11's packaging table (sql/013_distribution.sql there); a no-op once that migration is on this branch
sql "CREATE TABLE IF NOT EXISTS packaging (slug TEXT PRIMARY KEY REFERENCES videos(slug), title TEXT NOT NULL,
     thumbnail TEXT NOT NULL, publish_at TEXT NOT NULL, updated_at TEXT NOT NULL DEFAULT (datetime('now')))"
sql "INSERT INTO videos (slug, state) VALUES ('kept-in-backup-aaaaaa', 'proposed')"
mkdir -p "$b"; echo keep > "$b/notes.txt"
for d in $(seq -w 1 16); do SV_TODAY=2026-05-$d "$repo/bin/nightly.py" 2> "$t/err" || { cat "$t/err"; fail "nightly failed"; }; done
[ "$(ls "$b" | grep -c '^opportunities-.*\.db$')" = 14 ] || fail "not 14 backups: $(ls "$b")"
[ -f "$b/opportunities-2026-05-16.db" ] && [ -f "$b/opportunities-2026-05-03.db" ] && [ ! -e "$b/opportunities-2026-05-02.db" ] || fail "wrong backups kept"
[ -f "$b/notes.txt" ] || fail "rotation removed a file that isn't a backup"
[ "$(sqlite3 "$b/opportunities-2026-05-16.db" "SELECT slug FROM videos")" = kept-in-backup-aaaaaa ] || fail "backup lacks the DB's rows"
[ -z "$(ls -A "$b" | grep -v '^opportunities-2026-05-..\.db$' | grep -v notes.txt)" ] || fail "temp file left in backups/"

# --- Expired work files and MP4s are removed; nothing newer is touched (SV_TODAY 2026-06-01)
video() {  # slug state updated_at publish_at (or '' for no packaging row)
  sql "INSERT INTO videos (slug, state, updated_at) VALUES ('$1', '$2', '$3')"
  [ -z "$4" ] || sql "INSERT INTO packaging (slug, title, thumbnail, publish_at) VALUES ('$1', 't', 'thumbnail.jpg', '$4')"
  mkdir -p "$SV_MEDIA_DIR/$1/shots"; touch "$SV_MEDIA_DIR/$1/"{final.mp4,narration.wav,thumbnail.jpg} "$SV_MEDIA_DIR/$1/shots/shot-1.mp4"
}
video old-aaaaaa scheduled '2026-05-24 14:59:59' '2026-03-02 17:00'   # 05-24 23:59:59 local: 8 days after scheduling, 91 after publish
video edge-bbbbbb scheduled '2026-05-24 16:00:00' '2026-03-03 17:00'  # 05-25 01:00 local: exactly 7 and 90 days
video soon-cccccc scheduled '2026-01-01 00:00:00' '2026-06-05 17:00'  # old scheduling, publish still ahead
video held-dddddd gate2_approved '2026-01-01 00:00:00' '2026-01-02 17:00'  # past Gate 2 but not on YouTube
video flag-eeeeee flagged '2026-01-01 00:00:00' '2026-01-02 17:00'
sql "INSERT INTO videos (slug, state, updated_at) VALUES ('nofolder-ffffff', 'scheduled', '2026-01-01 00:00:00')"
"$repo/bin/nightly.py" 2> "$t/err" || { cat "$t/err"; fail "nightly failed on retention"; }
[ -z "$(ls -A "$SV_MEDIA_DIR/old-aaaaaa")" ] || fail "expired work files or MP4 kept: $(ls -A "$SV_MEDIA_DIR/old-aaaaaa")"
[ "$(ls -A "$SV_MEDIA_DIR/soon-cccccc")" = final.mp4 ] || fail "expired work files kept, or an MP4 before 90 days removed"
for s in edge-bbbbbb held-dddddd flag-eeeeee; do
  [ "$(find "$SV_MEDIA_DIR/$s" -type f | wc -l)" = 4 ] || fail "$s: files removed too early"
done
[ "$(ls "$b" | grep -c '^opportunities-.*\.db$')" = 14 ] && [ -f "$b/notes.txt" ] || fail "retention touched backups/"
"$repo/bin/nightly.py" 2> "$t/err" || { cat "$t/err"; fail "nightly failed on a second run"; }
echo "schedule_test: ok"
