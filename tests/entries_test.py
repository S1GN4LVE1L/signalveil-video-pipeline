#!/usr/bin/env python3
"""chat-news.py and papers.py against a throwaway state folder, with canned pages in place of fetch(): no network, no model."""
import contextlib, fcntl, importlib, io, json, os, pathlib, sqlite3, sys, tempfile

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


locked = []


def fake_fetch(url, max_bytes=-1, pin=None, binary=False):
    asked.append((url, pin))
    if (state / "entries.lock").exists():
        with open(state / "entries.lock") as other:
            try:
                fcntl.flock(other, fcntl.LOCK_EX | fcntl.LOCK_NB)
                locked.append(False)
            except BlockingIOError:
                locked.append(True)
    page = PAGES.get(url)
    if page is None or not binary:
        return page and page[:max_bytes]
    return page.encode() if len(page.encode()) <= max_bytes else None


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
    {"title": "Key links", "urls": ["https://gone.example.io/y?token=hunter2", "https://gone.example.io/z#hunter2"]},
    {"title": "Odd links", "urls": ["https://me:secret@lab.example.com/paper", {"url": "https://lab.example.com/paper"}, "https://[bad/", "https://news.example.org/a"]},
]) + "\n```\n"
out, err = run(chat, REPLY)
got = json.loads(file.read_text())
check(out.split(" entries")[0], "added 2", "entries added")
check([e["id"] for e in got], [7, -1, -2], "ids: the feed's kept, new ones below 0")
check((got[1]["title"], got[1]["excerpt"]), ("Lab & paper", "What the paper says."), "title and excerpt are the page's own")
check((got[2]["title"], got[2]["excerpt"]), ("News title", "First words."), "og:title, then the body text")
check("999%" in file.read_text(), False, "the chat's own words in the entries")
check("fewer than 2 domains loaded: One site only" in err, True, "a one-domain story reported as left out")
check([u for u, _ in asked if any(x in u for x in ("intra", "plain", "q.example", "passwd", "secret"))], [], "refused URLs requested")
check({pin for _, pin in asked}, {"93.184.216.34"}, "addresses requests are pinned to")
check(set(locked), {True}, "a second import kept out while one reads and writes the day's file")
check("secret" in err, False, "a link's password in the log")
check("hunter2" in err, False, "a key in a link's query or fragment in the log")
check("https://gone.example.io/y" in err, True, "the rest of that link in the log")
check("https://[bad/" in err, True, "a link with a bad host reported, and the rest still added")
check("{'url'" in err, True, "a link that is no string reported, and the rest still added")
check(run(chat, REPLY)[0].split(" entries")[0], "added 0", "entries added by a second run")
try:
    run(chat, "Sorry, here is some prose")
    sys.exit("FAIL: prose accepted")
except SystemExit as e:
    check("not a JSON array" in str(e), True, f"prose refused with its reason ({e})")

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
new = json.loads(file.read_text())[3:]
check([(e["id"], e["feed"], e["title"], e["url"]) for e in new],
      [(-3, "arXiv", "Agents leak", "https://arxiv.org/abs/2612.00002"), (-4, "arXiv", "GitHub - acme/leak", "https://github.com/acme/leak")],
      "a paper and its repo, on 2 domains")
check(new[0]["excerpt"], "We test 5 agents.", "the abstract as the excerpt")
check("names no GitHub repo of its own: https://arxiv.org/abs/2612.00003" in err, True, "a paper without code reported as left out")
check({pin for _, pin in asked}, {"93.184.216.34"}, "addresses arXiv and repo requests are pinned to")
check([u for u, _ in asked], ["https://arxiv.org/abs/2612.00002", "https://arxiv.org/abs/2612.00003", "https://arxiv.org/html/2612.00003", "https://arxiv.org/abs/2612.00004", "https://github.com/acme/leak"],
      "pages read: best score first, each once, no seen paper, no odd id")
check(ran.read_text(), f"{state}/radar/2026-12-26\n", "radar's own state left alone")
check(run(papers)[0].split(" entries")[0], "added 0", "entries added by a second run")
check(ran.read_text().count("\n"), 1, "times arXiv was asked in a day")

# the full text names the authors' own repo: one repo outside the references, said to be the paper's code
BIB = '<section id="bib" class="ltx_bibliography"><a href="https://github.com/cited/tool">t</a></section>'
A = "https://github.com/acme/bench"
for page, want, what in [
    (f'<p>Our code is available at <a href="{A}">{A}</a>.</p>{BIB}{FOOT}<a href="https://github.com/brucemiller/LaTeXML">', A, "code said to be available"),
    (f'<p>Our code: <a href="{A}">1</a></p><a href="https://github.com/brucemiller/LaTeXML">', A, "the converter's link on a page without references"),
    (f"<p>\\code {A}.git</p>{BIB}", A, "a link that is plain text"),
    (f'<p>We depend on Bench.<a href="{A}">1</a></p>', None, "a tool the title starts with"),
    (f'<p>We release a dataset. It was made with Bench <a href="{A}">1</a>.</p>', None, "a tool named after a sentence that releases something"),
    (f'<p>Our code is available. We scan with Semgrep <a href="{A}">1</a>.</p>', None, "a tool named after a sentence on the code"),
    (f'<p>Our code builds on Bench <a href="{A}">1</a>.</p>', None, "a tool the code builds on"),
    (f'<p>We release a dataset at <a href="{A}">1</a>.</p>', None, "a dataset that is released"),
    (f'<p>We release our code at <a href="{A}">1</a>.</p>', A, "code that is released"),
    (f"<p>The authors' implementation can be found at <a href=\"{A}\">1</a>.</p>", A, "an implementation that can be found"),
    (f'<p>Project repository: <a href="{A}">1</a></p>', A, "the project's repository"),
    (f'<p>Our code: <a href="https://github.com/brucemiller/other">1</a></p>', "https://github.com/brucemiller/other", "another repo of the converter's author"),
    (f'<p>We scan with Semgrep.<a href="{A}">1</a></p>{BIB}', None, "a tool the paper only uses"),
    (f'<p>We run Claude Code <a href="{A}">1</a> on it.</p>{BIB}', None, "a tool with code in its name"),
    (f'<p>We run vLLM, available at <a href="{A}">1</a>.</p>', None, "a tool that is available"),
    (f'<p>We run Claude Code, available at <a href="{A}">1</a>.</p>', None, "an available tool with code in its name"),
    (f'<p>The parser is Semgrep, released under MIT at <a href="{A}">1</a>.</p>', None, "a tool that is released"),
    (f'<p>The dataset is available at <a href="{A}">1</a>.</p>', None, "a dataset"),
    (f'<p>Agents fail. Code and data are available at <a href="{A}">1</a>.</p>', A, "a sentence that starts with code"),
    (f'<p>The system is open source under the MIT license at <a href="{A}">1</a>.</p>', A, "the paper's system is open source"),
    (f'<p>Our code is available.</p>{BIB}', None, "a repo only in the references"),
    (f'<p>Our code: <a href="{A}">x</a>. Baseline code: <a href="https://github.com/other/base">y</a></p>', None, "two repos"),
    (f'<p>Our code: <a href="{A}">x</a>, mirrored at <a href="https://github.com/Acme/Bench">y</a></p>', A, "one repo in two spellings"),
]:
    check(papers.own_repo(page), want, f"own_repo: {what}")
file.write_text(kept := file.read_text())
PAGES |= {"https://arxiv.org/html/2612.00003": f"<p>Our code is available at {A}</p>", A: "<title>GitHub - acme/bench</title>"}
check(run(papers)[0].split(" entries")[0], "added 2", "entries of a paper whose full text names its repo")
check([e["url"] for e in json.loads(file.read_text())[-2:]], ["https://arxiv.org/abs/2612.00003", A], "the paper's page and its repo")
file.write_text(kept)
PAGES["https://arxiv.org/html/2612.00003"] = f"<p>Our code is available at {A}</p>" + "x" * 1_000_000 + "https://github.com/other/base"
check(run(papers)[0].split(" entries")[0], "added 0", "entries of a paper whose second repo comes after 1 MB")
file.write_text(kept)
PAGES["https://arxiv.org/html/2612.00003"] = f"<p>Our code is available at {A}</p>" + "x" * papers.FULL
check(run(papers)[0].split(" entries")[0], "added 0", "entries of a paper too long to read whole")
del PAGES["https://arxiv.org/html/2612.00003"]
file.write_text(kept)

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
