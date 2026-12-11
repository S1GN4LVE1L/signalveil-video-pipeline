#!/usr/bin/env python3
"""Reconcile the Vault queue with opportunities.db (ADR 0002).

1. A file outside the folder the DB last put it in was moved by the Founder: a move to approved/ or
   rejected/ (optional `reason:` line) from a state waiting on the Founder is applied; any other move
   opens an Attention item and the file stays where it is.
   A Held Video (flagged, with why in videos.hold) keeps that Attention item open until the Founder moves it:
   to rejected/ rejects it, to approved/ sends a Held Script back (state approved), accepts a Voiceover Held by the
   caption checks (state checked) or takes a render Held by the assembly checks to Gate 2 as it is (state gate2_pending);
   either way the hold is cleared.
2. Every other file is moved to the folder its state maps to, and its frontmatter `state`,
   `rejection_reason` and `updated` are rewritten from the DB.
3. The `## Attention` section at the top of the daily note lists open problems and items waiting on the Founder.
Env: VAULT, SV_STATE_DIR (holds opportunities.db), SV_TODAY (YYYY-MM-DD), SV_NOTIFY (command run with the message of each new Attention item).
"""
import os, pathlib, re, shutil, subprocess, sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lib"))
from svdb import QUEUE, TODAY, connect, write_note_section

FOLDERS = ("pending", "approved", "rejected", "ready", "flagged", "published")
# state waiting on the Founder -> state after approval
APPROVE = {"proposed": "approved", "judged": "gate1_approved", "stills_pending": "stills_approved", "gate2_pending": "gate2_approved"}


def folder_for(state):
    if state in ("proposed", "judged", "stills_pending"):
        return "pending"
    if state == "gate2_pending":
        return "ready"
    if state in ("failed", "flagged"):
        return "flagged"
    if state == "rejected":
        return "rejected"
    if state == "scheduled":
        return "published"
    return "approved"


def attention(db, slug, message, new):
    cur = db.execute("INSERT OR IGNORE INTO attention (slug, message) VALUES (?, ?)", (slug, message))
    if cur.rowcount:
        new.append(f"{slug}: {message}")
    return message


def rewrite_frontmatter(path, row):
    text = path.read_text()
    m = re.match(r"---\n(.*?)\n---\n", text, re.S)
    lines, body = (m.group(1).split("\n"), text[m.end():]) if m else ([], text)
    owned = {"state": row["state"], "rejection_reason": row["rejection_reason"], "updated": row["updated_at"]}
    lines = [l for l in lines if not (m := re.match(r"(\w+):", l)) or m.group(1) not in owned]  # top-level keys only
    lines += [f"{k}: {v}" for k, v in owned.items() if v is not None]
    new = "---\n" + "\n".join(lines) + "\n---\n" + body
    if new != text:
        path.write_text(new)


def write_attention_note(db):
    problems = db.execute("SELECT slug, message FROM attention WHERE resolved_at IS NULL ORDER BY id").fetchall()
    waiting = db.execute("SELECT slug, state FROM videos WHERE state IN ('proposed','judged','stills_pending','gate2_pending') ORDER BY slug").fetchall()
    out = ["## Attention", ""]
    out += [f"- ⚠ [[{p['slug']}]]: {p['message']}" for p in problems]
    label = {"proposed": "pick or reject", "judged": "Gate 1", "stills_pending": "Stills approval", "gate2_pending": "Gate 2"}
    out += [f"- [[{w['slug']}]]: waiting for {label[w['state']]}" for w in waiting]
    if not problems and not waiting:
        out.append("- nothing waiting")
    write_note_section("attention", out, top=True)


def reconcile_item(db, slug, paths, new):
    """Applies one file; returns the open Attention message for it, or None. File moves come last."""
    row = db.execute("SELECT * FROM videos WHERE slug = ?", (slug,)).fetchone()
    if row is None:
        return attention(db, slug, "file in the queue is not in the state database; left where it is", new)
    if len(paths) > 1:
        return attention(db, slug, "file is in more than one queue folder; left where it is", new)
    path, folder = paths[0], paths[0].parent.name
    home = row["folder"] or folder_for(row["state"])  # not placed yet: the writer put it where its state belongs
    if folder != home:  # moved by the Founder
        if row["state"] in APPROVE and folder == "approved":
            db.execute("UPDATE videos SET state = ?, updated_at = datetime('now') WHERE slug = ?", (APPROVE[row["state"]], slug))
        elif row["state"] == "flagged" and folder == "approved":  # a Held Script sent back; a Held Voiceover or render accepted
            db.execute("""UPDATE videos SET state = CASE WHEN slug IN (SELECT slug FROM assemblies) THEN 'gate2_pending'
                          WHEN slug IN (SELECT slug FROM checks) THEN 'checked' ELSE 'approved' END,
                          hold = NULL, updated_at = datetime('now') WHERE slug = ?""", (slug,))
        elif (row["state"] in APPROVE or row["state"] == "flagged") and folder == "rejected":
            db.execute("UPDATE videos SET state = 'rejected', rejection_reason = ?, updated_at = datetime('now') WHERE slug = ?",
                       (rejection_reason(path.read_text()), slug))
        else:
            rewrite_frontmatter(path, row)  # hand edits are overwritten even while the move is refused
            state = "Held" if row["state"] == "flagged" else row["state"]
            return attention(db, slug, f"moved to {folder}/ while {state}; only a pick, Gate 1, Stills, Gate 2 or a Held Video can be approved or rejected. Move it back to {home}/", new)
        row = db.execute("SELECT * FROM videos WHERE slug = ?", (slug,)).fetchone()
    rewrite_frontmatter(path, row)
    target = QUEUE / folder_for(row["state"]) / path.name
    db.execute("UPDATE videos SET folder = ? WHERE slug = ?", (target.parent.name, slug))
    if target != path:
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.move(path, target)
    return attention(db, slug, row["hold"], new) if row["state"] == "flagged" and row["hold"] else None  # Held: in Attention


def rejection_reason(text):
    """The Founder's last `reason:` line, if it is one word (glossary); anything else is ignored."""
    lines = re.findall(r"^reason:[ \t]*(.*?)\s*$", text, re.M)
    return lines[-1].lower() if lines and re.fullmatch(r"[A-Za-z][A-Za-z-]{0,30}", lines[-1]) else None


def main():
    db = connect()
    new = []
    files = {}
    for folder in FOLDERS:
        for f in sorted((QUEUE / folder).glob("*.md")):
            files.setdefault(f.stem, []).append(f)
    db.execute("BEGIN IMMEDIATE")  # hold the write lock before any file moves
    open_now = set()
    for slug, paths in files.items():
        db.execute("SAVEPOINT item")
        try:
            msg = reconcile_item(db, slug, paths, new)
            db.execute("RELEASE item")
        except Exception as e:  # one bad file must not abort the run after earlier files moved
            db.execute("ROLLBACK TO item")
            db.execute("RELEASE item")
            print(f"reconcile: {slug}: {e!r}", file=sys.stderr)
            msg = "could not reconcile this file; left where it is"
            attention(db, slug, msg, new)
        if msg:
            open_now.add((slug, msg))
    for row in db.execute("SELECT slug, folder FROM videos WHERE folder IS NOT NULL AND state NOT IN ('rejected', 'scheduled')").fetchall():
        if row["slug"] not in files:
            open_now.add((row["slug"], attention(db, row["slug"], f"file is missing from {row['folder']}/", new)))
    # competitors.py, voice.py, shots.py, check.py and assemble.py raise and resolve their own competitor-UC<channel>, VOICE-,
    # SHOTS-, CHECKS- and ASSEMBLY-<slug> items, stage.sh its STAGE-<step> items;
    # GLOB is case-sensitive and Video slugs are lowercase
    for a in db.execute("""SELECT id, slug, message FROM attention WHERE resolved_at IS NULL
                           AND slug NOT GLOB 'competitor-UC*' AND slug NOT GLOB 'VOICE-*' AND slug NOT GLOB 'SHOTS-*'
                           AND slug NOT GLOB 'CHECKS-*' AND slug NOT GLOB 'ASSEMBLY-*' AND slug NOT GLOB 'STAGE-*'""").fetchall():
        if (a["slug"], a["message"]) not in open_now:
            db.execute("UPDATE attention SET resolved_at = datetime('now') WHERE id = ?", (a["id"],))
    write_attention_note(db)
    db.execute("COMMIT")
    notify = os.environ.get("SV_NOTIFY", "notify-send")
    for msg in new:
        if shutil.which(notify):
            subprocess.run([notify, "Signalveil: needs attention", msg], check=False)
        print(f"attention: {msg}", file=sys.stderr)


if __name__ == "__main__":
    main()
