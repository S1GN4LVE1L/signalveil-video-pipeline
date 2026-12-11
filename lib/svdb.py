"""Paths, DB and daily-note helpers shared by bin/ scripts.
Env: VAULT, SV_STATE_DIR (holds opportunities.db), SV_MEDIA_DIR (media per Video slug), SV_TODAY (YYYY-MM-DD)."""
import codecs, datetime, ipaddress, os, pathlib, re, socket, sqlite3, subprocess, sys, urllib.parse

REPO = pathlib.Path(__file__).resolve().parent.parent
VAULT = pathlib.Path(os.environ.get("VAULT", pathlib.Path.home() / "Documents/Vault"))
STATE = pathlib.Path(os.environ.get("SV_STATE_DIR") or pathlib.Path(os.environ.get("XDG_STATE_HOME") or pathlib.Path.home() / ".local/state") / "signalveil")
DB = STATE / "opportunities.db"
QUEUE = VAULT / "VideoQueue"
MEDIA = pathlib.Path(os.environ.get("SV_MEDIA_DIR") or STATE / "media")  # spec story 63: media never goes in the Vault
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


def public_ip(url):
    """SSRF guard for a third-party https URL: the address to pin curl to, or None when the URL has a port other than 443
    or its host resolves to any non-public address (loopback, private, link-local, reserved).
    SV_RESOLVE ("host=ip ...", "*=ip" for any host) replaces DNS, for tests only."""
    u = urllib.parse.urlsplit(url)
    try:
        if not u.hostname or u.port not in (None, 443):
            return None
        fake = dict(p.split("=", 1) for p in os.environ.get("SV_RESOLVE", "").split())
        literal = re.fullmatch(r"[0-9.]+|[0-9a-f:.]*:[0-9a-f:.]*", u.hostname)  # an address in the URL needs no DNS
        addrs = ([u.hostname] if literal else [fake.get(u.hostname) or fake["*"]] if fake else
                 [a[4][0] for a in socket.getaddrinfo(u.hostname, 443, proto=socket.IPPROTO_TCP)])
        ips = [ipaddress.ip_address(a.split("%")[0]) for a in addrs]
    except (KeyError, OSError, ValueError):
        return None
    # ::ffff:127.0.0.1 is loopback; Python 3.13+ already says so, older ones may not (not mutation-checkable on 3.13+)
    ips = [ip.ipv4_mapped or ip if ip.version == 6 else ip for ip in ips]
    return str(ips[0]) if ips and all(ip.is_global for ip in ips) else None


def fetch(url, headers=(), max_bytes=-1, pin=None, binary=False):
    """GET through curl (URL and headers on stdin, so keys stay out of the process list); the body, or None on failure.
    A body over max_bytes stops the download there: its first max_bytes are kept (text), or None (binary: a cut file is useless).
    binary: the body as bytes, not decoded.
    pin: the address from public_ip(url); curl connects only to it, so DNS can't change between check and fetch."""
    cfg = f'url = "{url}"\n' + "".join(f'header = "{h}"\n' for h in headers)
    if pin:
        host = urllib.parse.urlsplit(url).hostname
        cfg += f'resolve = "{host}:443:{f"[{pin}]" if ":" in pin else pin}"\n'
    with subprocess.Popen(["curl", "-sS", "--fail", "--max-time", "20", "-K", "-"],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL) as p:
        p.stdin.write(cfg.encode())
        p.stdin.close()
        body = p.stdout.read(max_bytes + 1 if max_bytes >= 0 else -1)
        if 0 <= max_bytes < len(body):
            p.kill()
            if binary:
                return None
            return codecs.getincrementaldecoder("utf-8")().decode(body[:max_bytes])  # a character cut at the cap is dropped
    return None if p.returncode else body if binary else body.decode()


def worker(name, text):
    """stdout of bin/sv-claude <name>, or None if it failed."""
    r = subprocess.run([str(REPO / "bin/sv-claude"), name], input=text, capture_output=True, text=True)
    if r.returncode:
        print(f"{pathlib.Path(sys.argv[0]).stem}: {name} worker exited {r.returncode}: {r.stderr.strip()[:300]}", file=sys.stderr)
        return None
    return r.stdout.strip()


def vidiq_balance():
    """vidIQ credits left, read by the balance worker; None when unreadable (callers fail closed)."""
    reply = worker("balance", "balance\n")
    if reply and re.fullmatch(r"[0-9]{1,9}", reply):
        return int(reply)
    print(f"{pathlib.Path(sys.argv[0]).stem}: vidIQ balance unreadable ({(reply or '')[:40]!r}); no vidIQ call while it is", file=sys.stderr)
    return None
