#!/usr/bin/env python3
"""Today's agent and security papers -> today's entries (lib/entries.py), for bin/feed-opportunities.sh to score.

1. radar's bin/arxiv-fetch picks the papers: arXiv's announcements scored by radar's config/interests.md. It runs with its own
   state in $SV_STATE_DIR/radar/<date>/, so radar's scheduled job keeps its own list of seen papers. A second run that day
   reuses that list.
2. Best score first, each paper's arXiv page is read for its code: the first GitHub repo it links. When it links none, the
   full text (arxiv.org/html) is read for the authors' own repo (own_repo; in doubt, none). No repo, no story, since
   a Script needs 2 domains. Papers already in seen_urls are skipped.
Calls no model. arXiv announces nothing on weekends and some holidays. Env: see lib/svdb.py; SV_ARXIV_FETCH (default
~/projects/radar/bin/arxiv-fetch); SV_ARXIV_GAP (seconds between arXiv requests, default 3, their rule).
"""
import html, json, os, pathlib, re, subprocess, sys, time

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lib"))
from entries import add, load
from svdb import STATE, TODAY, canonical, connect

FETCH = os.environ.get("SV_ARXIV_FETCH") or str(pathlib.Path.home() / "projects/radar/bin/arxiv-fetch")
GAP = float(os.environ.get("SV_ARXIV_GAP") or 3)
READ, KEEP = 20, 6  # papers read (one or two arXiv pages each), papers added a day
FULL = 10_000_000  # bytes of a full text; a longer one is left out, since a second repo could be in the rest
# What the sentence that links a repo says when it is the paper's own: that its code is available, or a label such as "Code:".
# "Available" alone would let a dataset or "vLLM, available at <link>" pass, and a bare "code" would let "VS Code <link>" pass.
CODE = r"\b(code|implementation|software|artifacts?|scripts?|harness|suite|system)\b"
OWN = re.compile(rf"\b(our (\w+ )?(code|artifact)|code:|(project|code) (repository|page):)|[\\\[]code\b|\bwe (\w+ )?release\b.*{CODE}"
                 rf"|(\b(our|the|all|source|and)\b.*?|^){CODE}.*\b(available|released|open[- ]sourced?|found|hosted)\b", re.I)
# and what it says of code by others
OTHERS = re.compile(r"\b(us(e|es|ed|ing)|(builds?|built|based|depends?|runs?) (up)?on|built with|adapt\w*|extends?|fork\w*|baselines?)\b", re.I)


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


def repos(body):
    """Each GitHub repo link and where it starts, without arXiv's own and the one of its HTML converter."""
    for m in re.finditer(r"https?://(?:www\.)?github\.com/([\w-]+)/([\w.-]*\w)", body):
        repo = f"{m[1]}/{m[2].removesuffix('.git')}"
        if m[1].lower() != "arxiv" and repo.lower() != "brucemiller/latexml":
            yield f"https://github.com/{repo}", m.start()


def sentence(before):
    """The end of the sentence that leads to a link; a footnote's number after the full stop still belongs to it."""
    last = re.split(r"[.!?]\)?\s", re.sub(r"[.\s\d]+$", "", before))[-1].strip()
    return last if len(last) <= 200 else "… " + last[-200:]


def own_repo(body):
    """The authors' own repo in a paper's full text, or None. The text before the references must link one repo and no other,
    in a sentence that says it is their code. In doubt the paper is left out: a tool it only uses would pass as a second source."""
    body = re.sub(r"<(script|style)\b.*?</\1\s*>", " ", body, flags=re.I | re.S)
    body = re.split(r"<section\b[^>]*\bltx_bibliography\b", body)[0]
    body = re.sub(r"""<a\b[^>]*?\bhref\s*=\s*["']([^"']*)["'][^>]*>""", r" \1 ", body, flags=re.I)
    text = re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]*>", " ", body)))
    found = list(repos(text))
    if len({url.lower() for url, _ in found}) != 1:
        return None
    said = [sentence(text[max(0, at - 1000):at]) for _, at in found]
    return found[0][0] if any(OWN.search(s) and not OTHERS.search(s) for s in said) else None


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
            continue
        if not (code := next((url for url, _ in repos(body)), None)):
            time.sleep(GAP)
            code = own_repo(load(url.replace("/abs/", "/html/"), whole=FULL) or "")
        if code:
            pages[url] = body
            stories.append((paper["id"], [url, code]))
        else:
            log(f"left out, names no GitHub repo of its own: {url}")
    add("arXiv", stories, log, pages)


if __name__ == "__main__":
    main()
