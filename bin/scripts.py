#!/usr/bin/env python3
"""Picked Opportunities -> Scripts checked by the Gate 1 judge (plan Phases 2 and 4, issue #6).

1. write: each `approved` Video gets a Script from the tool-less `bin/sv-claude script` pass, whose only input is its
   Opportunity's validated record. The reply must match schemas/script.schema.json, cite only the record's Claims (by number)
   and source URLs; it is retried once. Then the Video is `scripted`.
2. judge: plain code fetches only the URLs the Script cites (http(s), text capped), and the tool-less `bin/sv-claude judge`
   pass gives one verdict per Claim with a quote from its source (schemas/verdicts.schema.json; the quote must be in that
   source). An unusable reply is retried once. All supported: `judged`, waiting at Gate 1. Anything else, an unusable reply
   or an unfetchable source: `flagged`, with why in scripts.hold, which reconcile shows in Attention.
The Script file is rewritten in place; reconcile moves it (ADR 0002). Env: see lib/svdb.py.
"""
import html, json, pathlib, re, subprocess, sys

sys.dont_write_bytecode = True  # importing bin/opportunities.py must leave no __pycache__ in bin/
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lib"))
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from svdb import QUEUE, REPO, connect, fetch
from opportunities import check_keywords, clean, schema_errors

SCRIPT_SCHEMA = json.loads((REPO / "schemas/script.schema.json").read_text())
VERDICT_SCHEMA = json.loads((REPO / "schemas/verdicts.schema.json").read_text())
SOURCE_CHARS = 6000  # per source page, after stripping HTML
# shortcut: the whole page is downloaded (svdb.fetch: 20 s timeout) before the cut; add a byte cap if huge pages show up


def log(msg):
    print(f"scripts: {msg}", file=sys.stderr)


def data(obj):
    # JSON never has '<' outside strings, so escaping it keeps any third-party text from closing its tag
    return json.dumps(obj, ensure_ascii=False).replace("<", "\\u003c")


def ask(worker, text, errors):
    """The parsed reply of the tool-less worker, retried once; None if both replies were unusable.
    errors(reply) lists what is wrong with a parsed reply."""
    for attempt in (1, 2):
        r = subprocess.run([str(REPO / "bin/sv-claude"), worker], input=text, capture_output=True, text=True)
        reply = r.stdout.strip()
        if m := re.fullmatch(r"```(?:json)?\n(.*)\n```", reply, re.S):
            reply = m.group(1)
        try:
            if r.returncode:
                raise ValueError(f"exited {r.returncode}: {r.stderr.strip()[:200]}")
            got = json.loads(reply)
            errs = errors(got)
        except ValueError as e:
            errs = [str(e)]
        if not errs:
            return got
        log(f"{worker} attempt {attempt}: unusable reply ({'; '.join(errs)[:300]})")
    return None


# --- 1. write
def script_errors(s, rec):
    errs = schema_errors(SCRIPT_SCHEMA, s)
    if errs:
        return errs
    errs += [f"Claim {c['claim']} is not one of the Opportunity's" for c in s["claims"] if c["claim"] > len(rec["claims"])]
    errs += [f"source {c['source_url']} is not one of the Opportunity's" for c in s["claims"] if c["source_url"] not in rec["source_urls"]]
    return errs


def write(row):
    rec = json.loads(row["record"])
    numbered = {"working_title": rec["working_title"], "claims": [{"claim": i, "text": c["text"]} for i, c in enumerate(rec["claims"], 1)],
                "source_urls": rec["source_urls"], "security_angle": rec["security_angle"]}
    text = (f"{(REPO / 'prompts/script.md').read_text()}\nSchema:\n{json.dumps(SCRIPT_SCHEMA)}\n"
            f"<opportunity>\n{data(numbered)}\n</opportunity>\n")
    s = ask("script", text, lambda s: script_errors(s, rec))
    if s is None:
        return None, "Script held at Gate 1: Script writer reply unusable after one retry"
    for c in s["claims"]:
        c["text"] = rec["claims"][c["claim"] - 1]["text"]  # the Opportunity's words, never the writer's
    return s, None


# --- 2. judge
def page_text(body):
    body = re.sub(r"(?is)<(script|style)\b.*?</\1\s*>", " ", body)
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]*>", " ", body))).strip()[:SOURCE_CHARS]


def verdict_errors(v, claims, sources):
    errs = schema_errors(VERDICT_SCHEMA, v)
    if errs:
        return errs
    if sorted(x["claim"] for x in v) != list(range(1, len(claims) + 1)):
        return ["not exactly one verdict per Claim"]
    for x in v:
        quote = re.sub(r"\s+", " ", x["quote"]).strip()
        if x["verdict"] != "not_found" and not quote:
            errs.append(f"Claim {x['claim']}: no quote")
        elif quote and quote not in sources[claims[x["claim"] - 1]["source_url"]]:
            errs.append(f"Claim {x['claim']}: quote is not in its source")
    return errs


def judge(s):
    """(verdicts, hold): hold is None only when every Claim is supported."""
    sources = {}
    for url in dict.fromkeys(c["source_url"] for c in s["claims"]):
        body = fetch(url) if re.fullmatch(r"https?://[^\s\"\\<>]+", url) else None  # quoted into curl's -K config
        if body is None:
            return None, f"Script held at Gate 1: could not fetch {url}"
        sources[url] = page_text(body)
    claims = [{"claim": i, "text": c["text"], "source_url": c["source_url"]} for i, c in enumerate(s["claims"], 1)]
    text = (f"{(REPO / 'prompts/judge.md').read_text()}\nSchema:\n{json.dumps(VERDICT_SCHEMA)}\n"
            f"<claims>\n{data(claims)}\n</claims>\n<sources>\n{data([{'url': u, 'text': t} for u, t in sources.items()])}\n</sources>\n")
    v = ask("judge", text, lambda v: verdict_errors(v, claims, sources))
    if v is None:
        return None, "Script held at Gate 1: judge reply unusable after one retry"
    v.sort(key=lambda x: x["claim"])
    words = {"contradicted": "contradicted by its source", "unsupported": "unsupported by its source", "not_found": "not found in its source"}
    held = [f"Claim {x['claim']} {words[x['verdict']]}" + (f': "{clean(x['quote'])[:200]}"' if x["quote"].strip() else "")
            for x in v if x["verdict"] != "supported"]
    return v, ("Script held at Gate 1: " + "; ".join(held)) if held else None


# --- the Script file (a view of the DB)
def script_file(db, slug, title):
    row = db.execute("SELECT v.state, v.opp_id, s.* FROM videos v JOIN scripts s USING (slug) WHERE slug = ?", (slug,)).fetchone()
    s = json.loads(row["script"] or "null")
    verdicts = {x["claim"]: x for x in json.loads(row["verdicts"] or "[]")}
    lines = ["---", f"title: {json.dumps(clean(title))}", f"opp_id: {row['opp_id']}", f"state: {row['state']}", "---", f"# {clean(title)}", ""]
    if row["hold"]:
        lines += [clean(row["hold"]), ""]
    if s:
        # quoted: a model line must never read as a `reason:` or frontmatter line
        lines += ["## Hook", "> " + clean(s["hook"]), "", "## Narration", "> " + clean(s["narration"]), "", "## Claims"]
        for i, c in enumerate(s["claims"], 1):
            x = verdicts.get(i)
            judged = f" {x['verdict'].replace('_', ' ')}" + (f': "{clean(x['quote'])}"' if x["quote"].strip() else "") if x else ""
            lines.append(f"{i}. {clean(c['text'])} (source: {c['source_url']}){judged}")
        lines.append("")
    if not row["hold"]:
        lines += ["Move this file to approved/ to pass Gate 1, or to rejected/ to reject it (add a one-word `reason:` line if you like).", ""]
    found = sorted(QUEUE.glob(f"*/{slug}.md"))
    path = found[0] if found else QUEUE / "approved" / f"{slug}.md"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(lines))


def main():
    check_keywords(SCRIPT_SCHEMA)
    check_keywords(VERDICT_SCHEMA)
    db = connect()
    # no transaction spans a model call or fetch; each step's UPDATE checks the state it started from
    for row in db.execute("SELECT v.slug, o.record FROM videos v JOIN opportunities o USING (opp_id) WHERE v.state = 'approved'").fetchall():
        try:
            s, hold = write(row)
        except Exception as e:  # one bad Video must not stop the others, nor be retried forever
            s, hold = None, f"Script held at Gate 1: Script writer failed ({type(e).__name__})"
        db.execute("INSERT OR REPLACE INTO scripts (slug, script, hold) VALUES (?, ?, ?)", (row["slug"], s and json.dumps(s), hold))
        db.execute("UPDATE videos SET state = ?, updated_at = datetime('now') WHERE slug = ? AND state = 'approved'",
                   ("flagged" if hold else "scripted", row["slug"]))
        script_file(db, row["slug"], json.loads(row["record"])["working_title"])
    for row in db.execute("""SELECT v.slug, o.record, s.script FROM videos v JOIN opportunities o USING (opp_id) JOIN scripts s USING (slug)
                             WHERE v.state = 'scripted'""").fetchall():
        try:
            verdicts, hold = judge(json.loads(row["script"]))
        except Exception as e:  # e.g. a source page that isn't UTF-8
            verdicts, hold = None, f"Script held at Gate 1: could not judge it ({type(e).__name__})"
        db.execute("UPDATE scripts SET verdicts = ?, hold = ?, updated_at = datetime('now') WHERE slug = ?",
                   (verdicts and json.dumps(verdicts), hold, row["slug"]))
        db.execute("UPDATE videos SET state = ?, updated_at = datetime('now') WHERE slug = ? AND state = 'scripted'",
                   ("flagged" if hold else "judged", row["slug"]))
        script_file(db, row["slug"], json.loads(row["record"])["working_title"])


if __name__ == "__main__":
    main()
