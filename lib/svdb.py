"""Paths, DB and daily-note helpers shared by bin/ scripts.
Env: VAULT, SV_STATE_DIR (holds opportunities.db), SV_TODAY (YYYY-MM-DD)."""
import codecs, datetime, os, pathlib, re, sqlite3, subprocess

REPO = pathlib.Path(__file__).resolve().parent.parent
VAULT = pathlib.Path(os.environ.get("VAULT", pathlib.Path.home() / "Documents/Vault"))
STATE = pathlib.Path(os.environ.get("SV_STATE_DIR") or pathlib.Path(os.environ.get("XDG_STATE_HOME") or pathlib.Path.home() / ".local/state") / "signalveil")
DB = STATE / "opportunities.db"
QUEUE = VAULT / "VideoQueue"
TODAY = os.environ.get("SV_TODAY") or datetime.date.today().isoformat()
SHORT = "duration_s BETWEEN 1 AND 60"  # a Competitor Short (GLOSSARY): one minute or shorter, live streams (0 s) excluded


def connect():
    """Opens opportunities.db in autocommit mode and applies any sql/NNN_*.sql newer than its user_version."""
    DB.parent.mkdir(parents=True, exist_ok=True)
    db = sqlite3.connect(DB, isolation_level=None)
    db.row_factory = sqlite3.Row
    version = db.execute("PRAGMA user_version").fetchone()[0]
    for f in sorted((REPO / "sql").glob("[0-9][0-9][0-9]_*.sql")):
        n = int(f.name[:3])
        if n > version:
            db.executescript(f.read_text() + f"\nPRAGMA user_version = {n};")
    return db


def write_note_section(name, lines, top=False):
    """Puts lines between <!-- name:start/end --> markers in today's daily note (the Digest note): replaced in place,
    else prepended (top) or appended. The Digest appends to this file and Obsidian syncs it: written only on change."""
    block = "\n".join([f"<!-- {name}:start -->", *lines, f"<!-- {name}:end -->"]) + "\n"
    note = VAULT / "Feeds" / f"{TODAY}.md"
    note.parent.mkdir(parents=True, exist_ok=True)
    old = note.read_text() if note.exists() else ""
    marked = re.compile(rf"<!-- {name}:start -->.*?<!-- {name}:end -->\n?", re.S)
    if top:
        new = block + marked.sub("", old)
    elif marked.search(old):
        new = marked.sub(lambda m: block, old, count=1)
    else:
        new = old + ("\n" if old else "") + block
    if new != old:
        note.write_text(new)


def fetch(url, headers=(), max_bytes=-1):
    """GET through curl (URL and headers on stdin, so keys stay out of the process list); the body, or None on failure.
    A body over max_bytes stops the download there: its first max_bytes are kept."""
    cfg = f'url = "{url}"\n' + "".join(f'header = "{h}"\n' for h in headers)
    with subprocess.Popen(["curl", "-sS", "--fail", "--max-time", "20", "-K", "-"],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL) as p:
        p.stdin.write(cfg.encode())
        p.stdin.close()
        body = p.stdout.read(max_bytes + 1 if max_bytes >= 0 else -1)
        if 0 <= max_bytes < len(body):
            p.kill()
            return codecs.getincrementaldecoder("utf-8")().decode(body[:max_bytes])  # a character cut at the cap is dropped
    return None if p.returncode else body.decode()
