#!/usr/bin/env python3
"""Nightly housekeeping (issue #12; plans/issue-12-schedule.md), run by the sv-nightly timer through stage.sh:
- backup: opportunities.db through SQLite's backup API to $SV_MEDIA_DIR/backups/opportunities-<SV_TODAY>.db; then only the
  14 newest are kept;
- retention, only for Videos in state `scheduled` (past Gate 2 and on YouTube): their work files (all but final.mp4 in
  $SV_MEDIA_DIR/<slug>/) more than 7 days (local dates) after they were scheduled (at or after the Gate 2 pass), final.mp4 more than
  90 days after its publish_at. A private draft (empty publish_at) keeps its final.mp4. Env: see lib/svdb.py.
"""
import contextlib, pathlib, shutil, sqlite3, sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lib"))
from svdb import MEDIA, TODAY, connect

KEEP = 14
BACKUPS = MEDIA / "backups"  # slugs end in -<6 hex>, so never a Video's folder


def log(msg):
    print(f"nightly: {msg}", file=sys.stderr)


def backup(db):
    BACKUPS.mkdir(parents=True, exist_ok=True)
    tmp = BACKUPS / f".opportunities-{TODAY}.db.tmp"
    tmp.unlink(missing_ok=True)
    with contextlib.closing(sqlite3.connect(tmp)) as out:
        db.backup(out)
    tmp.replace(BACKUPS / f"opportunities-{TODAY}.db")
    for old in sorted(BACKUPS.glob("opportunities-[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].db"))[:-KEEP]:
        old.unlink()
        log(f"removed backup {old.name}")


def retention(db):
    for (slug,) in db.execute("SELECT slug FROM videos WHERE state = 'scheduled' AND date(updated_at, 'localtime', '+7 days') < ?", (TODAY,)):
        folder = MEDIA / slug
        for p in sorted(folder.iterdir()) if folder.is_dir() else []:
            if p.name != "final.mp4":
                shutil.rmtree(p) if p.is_dir() else p.unlink()
                log(f"{slug}: removed work file {p.name}")
    for (slug,) in db.execute("""SELECT slug FROM videos JOIN packaging USING (slug)
                                 WHERE videos.state = 'scheduled' AND date(publish_at, '+90 days') < ?""", (TODAY,)):
        if (MEDIA / slug / "final.mp4").exists():
            (MEDIA / slug / "final.mp4").unlink()
            log(f"{slug}: removed final.mp4")


def main():
    db = connect()
    backup(db)
    retention(db)


if __name__ == "__main__":
    main()
