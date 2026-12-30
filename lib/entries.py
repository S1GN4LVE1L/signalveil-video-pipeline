"""Adds stories to today's entries file, the one rss-signalveil writes and bin/feed-opportunities.sh scores.
A story is a list of links. Each page is fetched here and its own title and description become the entry, so nothing a chat
or a list claims reaches a Script. A story is kept when pages from 2+ domains load, what proof asks for (#35)."""
import fcntl, html, json, os, re, sys, urllib.parse

from svdb import STATE, TODAY, canonical, domain, fetch, public_ip

MAX_URLS, MAX_BYTES, EXCERPT = 4, 1_000_000, 500


def one_line(text):
    return re.sub(r"\s+", " ", html.unescape(text)).strip()


def meta(body, *names):
    for name in names:
        for tag in re.findall(r"<meta\b[^>]*>", body, re.I):
            if re.search(rf"""(?:name|property)\s*=\s*["']?{re.escape(name)}["'\s/>]""", tag, re.I):
                if m := re.search(r"""content\s*=\s*(?:"([^"]*)"|'([^']*)')""", tag, re.I):
                    if value := one_line(m.group(1) or m.group(2) or ""):
                        return value
    return ""


def load(url):
    """The page's HTML, or None. The URL may come from a model or a feed: checked before anything is fetched."""
    if not isinstance(url, str) or not re.fullmatch(r"https://[^\s\"\\<>]+", url):
        return None
    try:
        if "@" in urllib.parse.urlsplit(url).netloc:  # a password or token in the link would reach the model
            return None
    except ValueError:  # bad brackets
        return None
    ip = public_ip(url)
    return (ip and fetch(url, max_bytes=MAX_BYTES, pin=ip)) or None


def describe(body):
    """(title, excerpt) from the page itself, or None when it has no title."""
    title = re.search(r"<title[^>]*>(.*?)</title>", body, re.I | re.S)
    title = meta(body, "og:title", "citation_title") or one_line(title.group(1) if title else "")
    text = re.sub(r"<(script|style|nav|header|title)\b.*?</\1\s*>", " ", body, flags=re.I | re.S)
    excerpt = meta(body, "og:description", "description") or one_line(re.sub(r"<[^>]*>", " ", text))
    return (title[:200], excerpt[:EXCERPT]) if title else None


def merge(path, feed, kept):
    """Adds the pages today's file lacks, below the ids it has. Returns how many. The caller holds the lock."""
    entries = json.loads(path.read_text()) if path.exists() else []
    have = {canonical(e["url"]) for e in entries if isinstance(e.get("url"), str)}
    next_id = min([0, *(e["id"] for e in entries if isinstance(e.get("id"), int))]) - 1  # below 0: never clashes with a feed entry
    added = 0
    for key, (url, title, excerpt) in kept:
        if key not in have:
            entries.append({"id": next_id, "feed": feed, "title": title, "url": url, "excerpt": excerpt})
            have.add(key)
            next_id, added = next_id - 1, added + 1
    if added:
        tmp = path.with_suffix(f".tmp{os.getpid()}")
        tmp.write_text(json.dumps(entries, ensure_ascii=False))
        tmp.replace(path)
    return added


def add(feed, stories, log, pages=None):
    """stories: [(name for the log, [url, ...])]. pages: {url: HTML} already loaded. Returns how many entries were added."""
    kept = []
    for name, urls in stories:
        loaded = {}
        for url in urls[:MAX_URLS]:
            body = isinstance(url, str) and ((pages or {}).get(url) or load(url))
            if got := body and describe(body):
                loaded[canonical(url)] = (url, *got)
            else:
                shown = re.sub(r"//[^/]*@", "//", str(url))[:200]  # no password in the log
                log(f"{name}: could not read {shown!r}")
        if len({domain(u) for u in loaded}) < 2:
            log(f"left out, fewer than 2 domains loaded: {name}")
            continue
        kept += loaded.items()
    path = STATE / "entries" / f"{TODAY}.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path.parent / ".lock", "w") as lock:  # papers.py and chat-news.py may run at once; the pages are loaded by now
        fcntl.flock(lock, fcntl.LOCK_EX)
        added = merge(path, feed, kept)
    print(f"added {added} entries to {path}")
    return added
