#!/usr/bin/env python3
"""chat-news.py and papers.py against a throwaway state folder, with canned pages in place of fetch(): no network, no model."""
import contextlib, fcntl, importlib, io, json, os, pathlib, sqlite3, sys, tempfile, threading

repo = pathlib.Path(__file__).resolve().parent.parent
tmp = tempfile.TemporaryDirectory()
state = pathlib.Path(tmp.name)
fetcher, ran = state / "arxiv-fetch", state / "ran"
os.environ |= {"SV_STATE_DIR": tmp.name, "VAULT": f"{tmp.name}/vault", "SV_TODAY": "2026-12-26", "SV_ARXIV_FETCH": str(fetcher),
               "SV_ARXIV_GAP": "0", "SV_RESOLVE": "intra.example.com=10.0.0.5 *=93.184.216.34"}
sys.path[:0] = [str(repo / "bin"), str(repo / "lib")]
import entries, papers
chat = importlib.import_module("chat-news")

PAGES = {
    "https://lab.example.com/paper": '<title>Lab &amp; paper</title><meta name="description" content="What the paper says.">',
    "https://news.example.org/a": '<title>t</title><meta property="og:title" content="News title"><script>no()</script><p>First words.</p>',
    "https://a.one.example.net/1": "<title>Same site</title>", "https://b.one.example.net/2": "<title>Same site</title>",
}
asked = []


def fake_fetch(url, max_bytes=-1, pin=None, **_):
    asked.append((url, pin))
    return PAGES.get(url)


def run(module, text=""):
    out, err = io.StringIO(), io.StringIO()
    sys.argv, sys.stdin = ["x"], io.StringIO(text)
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        module.main()
    return out.getvalue(), err.getvalue()


def check(got, want, what):
    if got != want:
        sys.exit(f"FAIL: {what}: expected {want!r}, got {got!r}")


entries.fetch = fake_fetch
file = state / "entries/2026-12-26.json"
file.parent.mkdir()
file.write_text(json.dumps([{"id": 7, "feed": "F", "title": "From a feed", "url": "https://feed.example.com/x", "excerpt": "e"}]))

# --- chat-news.py: only the links count, and each page speaks for itself
REPLY = "Here you go:\n```json\n" + json.dumps([
    {"title": "Chat says 999% faster", "why": "w", "urls": ["https://lab.example.com/paper", "https://news.example.org/a", "https://gone.example.io/x"]},
    {"title": "One site only", "urls": ["https://a.one.example.net/1", "https://b.one.example.net/2"]},
    {"title": "Hostile", "urls": ["https://intra.example.com/x", "http://plain.example.com/", 'https://q.example.com/"\nx', "file:///etc/passwd"]},
]) + "\n```\n"
out, err = run(chat, REPLY)
got = json.loads(file.read_text())
check(out.split(" entries")[0], "added 2", "entries added")
check([e["id"] for e in got], [7, -1, -2], "ids: the feed's kept, new ones below 0")
check((got[1]["title"], got[1]["excerpt"]), ("Lab & paper", "What the paper says."), "title and excerpt are the page's own")
check((got[2]["title"], got[2]["excerpt"]), ("News title", "First words."), "og:title, then the body text")
check("999%" in file.read_text(), False, "the chat's own words in the entries")
check("fewer than 2 domains loaded: One site only" in err, True, "a one-domain story reported as left out")
check([u for u, _ in asked if any(x in u for x in ("intra", "plain", "q.example", "passwd"))], [], "refused URLs requested")
check({pin for _, pin in asked}, {"93.184.216.34"}, "addresses requests are pinned to")
check(run(chat, REPLY)[0].split(" entries")[0], "added 0", "entries added by a second run")
try:
    run(chat, "Sorry, here is some prose")
    sys.exit("FAIL: prose accepted")
except SystemExit as e:
    check("not a JSON array" in str(e), True, f"prose refused with its reason ({e})")

# links that are not text, not a URL or carry a password are left out; the rest of the reply still counts
PAGES |= {"https://ok.example.info/1": "<title>One</title>", "https://ok.example.biz/2": "<title>Two</title>",
          "https://me:hunter2@ok.example.biz/2": "<title>Two</title>", "https://token@ok.example.info/1": "<title>One</title>"}
before = file.read_text()
out, err = run(chat, json.dumps([{"title": "Secrets", "urls": ["https://me:hunter2@ok.example.biz/2", "https://token@ok.example.info/1"]}]))
check((file.read_text(), "hunter2" in err, "token@" in err), (before, False, False), "links with a password or token: stored or logged")
check([u for u, _ in asked if "@" in u], [], "links with a password or token requested")
out, err = run(chat, json.dumps([{"title": "Odd", "urls": [{"href": "x"}, ["y"], "https://[bad/"]},
                                 {"title": "Good", "urls": ["https://ok.example.info/1", "https://ok.example.biz/2"]}]))
check(out.split(" entries")[0], "added 2", "entries added after a story of malformed links")

# two imports at once: the second waits, then adds to what the first wrote
kept = file.read_text()
got, lock = [], open(file.parent / ".lock", "w")
fcntl.flock(lock, fcntl.LOCK_EX)
late = threading.Thread(target=lambda: got.append(entries.add("Late", [("s", ["https://late.example.info/1", "https://late.example.biz/2"])], print)))
PAGES |= {"https://late.example.info/1": "<title>L1</title>", "https://late.example.biz/2": "<title>L2</title>"}
late.start(); late.join(0.5)
check(late.is_alive(), True, "an import waits for the one that is writing")
file.write_text(json.dumps(json.loads(kept) + [{"id": -50, "feed": "F", "title": "First", "url": "https://first.example.com/x", "excerpt": "e"}]))
lock.close(); late.join(10)
check(([e["id"] for e in json.loads(file.read_text())][-3:], got), ([-50, -51, -52], [2]), "both imports' entries")
file.write_text(kept)
asked.clear()

# --- papers.py: radar's list, best score first; a paper with a GitHub repo becomes two entries, one without is left out
ITEMS = [{"n": 1, "id": "2612.00001", "score": 3}, {"n": 2, "id": "2612.00002", "score": 9}, {"n": 3, "id": "2612.00003", "score": 5},
         {"n": 4, "id": "2612.00004", "score": 4}, {"id": "2612.00009", "seen_only": True}, {"n": 5, "id": "../../x?y", "score": 99}]
FAKE = f"""#!{sys.executable}
import json, os, pathlib
pathlib.Path({str(ran)!r}).open("a").write(os.environ["RADAR_HOME"] + "\\n")
p = pathlib.Path(os.environ["RADAR_HOME"], "state"); p.mkdir()
(p / "arxiv.pending.json").write_text({json.dumps(json.dumps({"items": ITEMS}))})
"""
fetcher.write_text(FAKE)
fetcher.chmod(0o755)
FOOT = '<a href="https://github.com/arXiv/arxiv-browse">arXiv</a>'
PAGES |= {
    "https://arxiv.org/abs/2612.00002": f'{FOOT}<meta name="citation_title" content="Agents leak"><title>x</title><meta property="og:description" content="We test 5 agents."> code: https://github.com/acme/leak.git. <a href="https://github.com/acme/other">',
    "https://github.com/acme/leak": '<title>GitHub - acme/leak</title><meta property="og:description" content="Leak tests.">',
    "https://arxiv.org/abs/2612.00003": f"<title>No code</title>{FOOT}",
    "https://arxiv.org/abs/2612.00001": "<title>Seen before</title>https://github.com/acme/old",
}
papers.connect().execute("INSERT INTO seen_urls VALUES ('https://arxiv.org/abs/2612.00001', '2026-12-20', 'o')")
asked.clear()
out, err = run(papers)
new = json.loads(file.read_text())[5:]
check([(e["id"], e["feed"], e["title"], e["url"]) for e in new],
      [(-5, "arXiv", "Agents leak", "https://arxiv.org/abs/2612.00002"), (-6, "arXiv", "GitHub - acme/leak", "https://github.com/acme/leak")],
      "a paper and its repo, on 2 domains")
check(new[0]["excerpt"], "We test 5 agents.", "the abstract as the excerpt")
check("links no GitHub repo: https://arxiv.org/abs/2612.00003" in err, True, "a paper without code reported as left out")
check([u for u, _ in asked], ["https://arxiv.org/abs/2612.00002", "https://arxiv.org/abs/2612.00003", "https://arxiv.org/abs/2612.00004", "https://github.com/acme/leak"],
      "pages read: best score first, each once, no seen paper, no odd id")
check(ran.read_text(), f"{state}/radar/2026-12-26\n", "radar's own state left alone")
check(run(papers)[0].split(" entries")[0], "added 0", "entries added by a second run")
check(ran.read_text().count("\n"), 1, "times arXiv was asked in a day")

(state / "radar/2026-12-26/state/arxiv.pending.json").unlink()
fetcher.write_text(f"#!{sys.executable}\nraise SystemExit(3)\n")
check("nothing that matches today" in run(papers)[1], True, "a day without papers is not a failure")
fetcher.write_text(f"#!{sys.executable}\nraise SystemExit('boom')\n")
try:
    run(papers)
    sys.exit("FAIL: a failed fetch passed")
except SystemExit as e:
    check("boom" in str(e), True, f"a failed fetch stops with its reason ({e})")
print("entries_test: ok")
