"""Paths, DB, daily-note, URL, text and schema-check helpers shared by bin/ scripts.
Env: VAULT, SV_STATE_DIR (holds opportunities.db), SV_MEDIA_DIR (media per Video slug), SV_TODAY (YYYY-MM-DD)."""
import codecs, datetime, ipaddress, json, math, os, pathlib, re, socket, sqlite3, subprocess, sys, urllib.parse

REPO = pathlib.Path(__file__).resolve().parent.parent
VAULT = pathlib.Path(os.environ.get("VAULT", pathlib.Path.home() / "Documents/Vault"))
STATE = pathlib.Path(os.environ.get("SV_STATE_DIR") or pathlib.Path(os.environ.get("XDG_STATE_HOME") or pathlib.Path.home() / ".local/state") / "signalveil")
DB = STATE / "opportunities.db"
QUEUE = VAULT / "VideoQueue"
MEDIA = pathlib.Path(os.environ.get("SV_MEDIA_DIR") or STATE / "media")  # spec story 63: media never goes in the Vault
TODAY = os.environ.get("SV_TODAY") or datetime.date.today().isoformat()
# shortcut: a fixed list stands in for "the vendor's own site"; extend when release claims from other hosts show up
PRIMARY_HOSTS = ("github.com", "gitlab.com", "pypi.org", "npmjs.com", "huggingface.co", "arxiv.org")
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
    try:
        u = urllib.parse.urlsplit(url)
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


def worker(name, text, pass_fds=()):
    """stdout of bin/sv-claude <name>, or None if it failed. It inherits pass_fds: a lock held there lasts as long as it does."""
    r = subprocess.run([str(REPO / "bin/sv-claude"), name], input=text, capture_output=True, text=True, pass_fds=pass_fds)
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


def canonical(url):
    """Lower-case scheme and host, no www., no utm_* parameters, fragment or trailing slash; None if unparseable."""
    try:
        u = urllib.parse.urlsplit(url.strip())
        host = (u.hostname or "").removeprefix("www.") + (f":{u.port}" if u.port else "")
    except ValueError:  # bad port or bracketed host: one hostile URL must not end the day's run
        return None
    query = urllib.parse.urlencode([(k, v) for k, v in urllib.parse.parse_qsl(u.query, keep_blank_values=True) if not k.lower().startswith("utm_")])
    return urllib.parse.urlunsplit((u.scheme.lower(), host, u.path.rstrip("/"), query, ""))


def cluster_sources(db, opp_id):
    """An Opportunity's source URLs (#40): its own, then the rest of its Cluster's. Scoring, the Pick and Gate 1 all read
    this list."""
    own = db.execute("SELECT cluster_id, record FROM opportunities WHERE opp_id = ?", (opp_id,)).fetchone()
    mates = db.execute("SELECT record FROM opportunities WHERE cluster_id = ? ORDER BY first_seen, opp_id", (own["cluster_id"],)).fetchall()
    return list(dict.fromkeys(u for r in (own, *mates) for u in json.loads(r["record"])["source_urls"]))


def voice_text(script):
    """What the Voiceover says: the hook, then the narration (#44)."""
    return f"{script['hook']} {script['narration']}"


def domain(url):
    host = urllib.parse.urlsplit(url).hostname or ""
    return ".".join(host.split(".")[-2:])  # shortcut: last two labels; wrong for co.uk-style suffixes


def clean(text):
    """Model text on one line, unable to open a wikilink or end a note section."""
    return re.sub(r"\s+", " ", str(text)).replace("<!--", "").replace("[[", "[").replace("]]", "]").strip()


# --- schema: the subset of JSON Schema the Doc's schema uses; anything else is refused so nothing goes unchecked
KEYWORDS = {"$schema", "type", "additionalProperties", "required", "properties", "items", "minItems", "maxItems",
            "maxLength", "enum", "minimum", "maximum", "pattern", "format"}
TYPES = {"object": dict, "array": list, "string": str, "boolean": bool}


def check_keywords(s):
    unknown = set(s) - KEYWORDS
    if unknown or s.get("format", "uri") != "uri":
        sys.exit(f"{pathlib.Path(sys.argv[0]).stem}: schema uses keywords this validator does not check: {sorted(unknown) or s['format']}")
    for sub in [*s.get("properties", {}).values(), *([s["items"]] if "items" in s else [])]:
        check_keywords(sub)


def schema_errors(s, v, path="record"):
    t = s.get("type")
    if t == "integer":
        ok = isinstance(v, int) and not isinstance(v, bool)
    else:
        ok = t is None or isinstance(v, TYPES[t])
    if not ok:
        return [f"{path} is not a {t}"]
    out = []
    if "enum" in s and (isinstance(v, bool) or v not in s["enum"]):
        out.append(f"{path} is not one of {s['enum']}")
    if isinstance(v, str):
        if len(v) > s.get("maxLength", math.inf):
            out.append(f"{path} is longer than {s['maxLength']}")
        # JSON Schema patterns are unanchored searches; a final $ must not accept a trailing newline as Python's does
        if "pattern" in s and not re.search(re.sub(r"(?<!\\)\$$", r"\\Z", s["pattern"]), v):
            out.append(f"{path} does not match {s['pattern']}")
        if s.get("format") == "uri":
            u = canonical(v) and urllib.parse.urlsplit(v)
            if not (u and u.scheme and u.netloc) or re.search(r"[\s\x00-\x1f\"<>]", v):
                out.append(f"{path} is not a URI")
    if isinstance(v, int) and not isinstance(v, bool):
        if v < s.get("minimum", -math.inf) or v > s.get("maximum", math.inf):
            out.append(f"{path} is outside {s.get('minimum')}..{s.get('maximum')}")
    if isinstance(v, list):
        if not s.get("minItems", 0) <= len(v) <= s.get("maxItems", math.inf):
            out.append(f"{path} has {len(v)} items")
        for i, x in enumerate(v):
            out += schema_errors(s.get("items", {}), x, f"{path}/{i}")
    if isinstance(v, dict):
        out += [f"{path} lacks {k}" for k in s.get("required", []) if k not in v]
        props = s.get("properties", {})
        if s.get("additionalProperties") is False:
            out += [f"{path} has additional property {k!r}" for k in v if k not in props]
        for k, sub in props.items():
            if k in v:
                out += schema_errors(sub, v[k], f"{k}" if path == "record" else f"{path}/{k}")
    return out
