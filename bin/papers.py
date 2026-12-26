#!/usr/bin/env python3
"""Today's agent and security papers -> today's entries (lib/entries.py), for bin/feed-opportunities.sh to score.

1. radar's bin/arxiv-fetch picks the papers: arXiv's announcements scored by radar's config/interests.md. It runs with its own
   state in $SV_STATE_DIR/radar/<date>/, so radar's scheduled job keeps its own list of seen papers. A second run that day
   reuses that list.
2. Best score first, each paper's arXiv page is read for its code: the first GitHub repo it links. No repo, no story, since a
   Script needs 2 domains. Papers already in seen_urls are skipped.
Calls no model. arXiv announces nothing on weekends and some holidays. Env: see lib/svdb.py; SV_ARXIV_FETCH (default
~/projects/radar/bin/arxiv-fetch); SV_ARXIV_GAP (seconds between arXiv requests, default 3, their rule).
"""
import json, os, pathlib, re, subprocess, sys, time

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lib"))
from entries import add, load
from svdb import STATE, TODAY, canonical, connect

FETCH = os.environ.get("SV_ARXIV_FETCH") or str(pathlib.Path.home() / "projects/radar/bin/arxiv-fetch")
GAP = float(os.environ.get("SV_ARXIV_GAP") or 3)
READ, KEEP = 20, 6  # arXiv pages read, papers added a day


def log(msg):
    print(f"papers: {msg}", file=sys.stderr)


def picked():
    """radar's papers of today, best score first."""
    home = STATE / "radar" / TODAY
    pending = home / "state" / "arxiv.pending.json"
    if not pending.exists():
        home.mkdir(parents=True, exist_ok=True)
        r = subprocess.run([FETCH], env={**os.environ, "RADAR_HOME": str(home)}, capture_output=True, text=True)
        if r.returncode == 3:
            log("arXiv announced nothing that matches today")
            return []
        if r.returncode or not pending.exists():
            sys.exit(f"papers: {FETCH} exited {r.returncode}: {r.stderr.strip()[-300:]}")
    items = [i for i in json.loads(pending.read_text())["items"] if re.fullmatch(r"[\w./-]+", str(i.get("id", ""))) and "n" in i]
    return sorted(items, key=lambda i: -i["score"])


def repo(body):
    """The first GitHub repo the page links that isn't arXiv's own, or None."""
    for owner, name in re.findall(r"https?://(?:www\.)?github\.com/([\w-]+)/([\w.-]*\w)", body):
        if owner.lower() != "arxiv":
            return f"https://github.com/{owner}/{name.removesuffix('.git')}"
    return None


def main():
    seen = {r[0] for r in connect().execute("SELECT canonical_url FROM seen_urls")}
    stories, pages, read = [], {}, 0
    for paper in picked():
        url = f"https://arxiv.org/abs/{paper['id']}"
        if canonical(url) in seen:
            continue
        if read == READ or len(stories) == KEEP:
            break
        if read:
            time.sleep(GAP)
        read += 1
        if not (body := load(url)):
            log(f"could not read {url}")
        elif code := repo(body):
            pages[url] = body
            stories.append((paper["id"], [url, code]))
        else:
            log(f"left out, links no GitHub repo: {url}")
    add("arXiv", stories, log, pages)


if __name__ == "__main__":
    main()
