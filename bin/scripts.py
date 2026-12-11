#!/usr/bin/env python3
"""Picked Opportunities -> Scripts checked by the Gate 1 judge (plan Phases 2 and 4, issue #6).

1. write: each `approved` Video gets a Script from the tool-less `bin/sv-claude script` pass, whose only input is its
   Opportunity's validated record. The reply must match schemas/script.schema.json, cite only the record's Claims (by number)
   and source URLs; it is retried once. Then the Video is `scripted`.
   The writer must cite every Claim of the Opportunity.
2. judge: plain rule checks first (cited sources are https links on at least 2 independent domains; a release Opportunity
   cites a primary source), then plain code fetches only the URLs the Script cites (public addresses on port 443, pinned;
   byte-capped download, text capped), and the tool-less `bin/sv-claude judge` pass gives one verdict per Claim with a quote from its source, and lists any statement
   of the hook or narration that no Claim backs (schemas/verdicts.schema.json; quotes and statements must be found verbatim).
   An unusable reply is retried once. All supported, nothing unbacked: `judged`, waiting at Gate 1. Anything else: `flagged`
   (Held, GLOSSARY), with why in scripts.hold, which reconcile shows in Attention.
The Script file is rewritten in place; reconcile moves it (ADR 0002). Env: see lib/svdb.py.
"""
import html, json, pathlib, re, subprocess, sys

sys.dont_write_bytecode = True  # importing bin/opportunities.py must leave no __pycache__ in bin/
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lib"))
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from svdb import QUEUE, REPO, connect, fetch, public_ip
from opportunities import PRIMARY_HOSTS, check_keywords, clean, domain, schema_errors
from reconcile import folder_for, rewrite_frontmatter

SCRIPT_SCHEMA = json.loads((REPO / "schemas/script.schema.json").read_text())
VERDICT_SCHEMA = json.loads((REPO / "schemas/verdicts.schema.json").read_text())
SOURCE_CHARS = 6000  # per source page, after stripping HTML
SOURCE_BYTES = 1_000_000  # the download stops here
HELD = "Script Held before Gate 1: "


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
    errs += [f"Claim {n} is not cited" for n in range(1, len(rec["claims"]) + 1) if n not in {c["claim"] for c in s["claims"]}]
    return errs


def write(row):
    rec = json.loads(row["record"])
    numbered = {"working_title": rec["working_title"], "claims": [{"claim": i, "text": c["text"]} for i, c in enumerate(rec["claims"], 1)],
                "source_urls": rec["source_urls"], "security_angle": rec["security_angle"]}
    text = (f"{(REPO / 'prompts/script.md').read_text()}\nSchema:\n{json.dumps(SCRIPT_SCHEMA)}\n"
            f"<opportunity>\n{data(numbered)}\n</opportunity>\n")
    s = ask("script", text, lambda s: script_errors(s, rec))
    if s is None:
        return None, HELD + "Script writer reply unusable after one retry"
    for c in s["claims"]:
        c["text"] = rec["claims"][c["claim"] - 1]["text"]  # the Opportunity's words, never the writer's
    return s, None


# --- 2. judge
def page_text(body):
    body = re.sub(r"(?is)<(script|style)\b.*?</\1\s*>", " ", body)
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]*>", " ", body))).strip()[:SOURCE_CHARS]


def norm(text):
    return re.sub(r"\s+", " ", text).strip()


def verdict_errors(reply, claims, sources, spoken):
    errs = schema_errors(VERDICT_SCHEMA, reply)
    if errs:
        return errs
    v = reply["claims"]
    if sorted(x["claim"] for x in v) != list(range(1, len(claims) + 1)):
        return ["not exactly one verdict per Claim"]
    errs += [f"unbacked statement not in the hook or narration: {u[:80]}" for u in reply["unbacked"] if norm(u) not in spoken]
    for x in v:
        quote = norm(x["quote"])
        if x["verdict"] != "not_found" and not quote:
            errs.append(f"Claim {x['claim']}: no quote")
        elif quote and quote not in sources[claims[x["claim"] - 1]["source_url"]]:
            errs.append(f"Claim {x['claim']}: quote is not in its source")
    return errs


def rules(s, rec):
    """Gate 1 rule checks in plain code, before any fetch: why the Script is Held, or None."""
    urls = list(dict.fromkeys(c["source_url"] for c in s["claims"]))
    for url in urls:
        if not re.fullmatch(r"https://[^\s\"\\<>]+", url):  # quoted into curl's -K config
            return f"{HELD}source {clean(url)[:200]} is not a plain https link"
    if len({domain(u) for u in urls}) < 2:
        return HELD + "its sources are on fewer than 2 independent domains"
    # primary source: a cited URL on PRIMARY_HOSTS (code or paper hosts), as in the Opportunity score's proof term
    if rec["is_release_claim"] and not {domain(u) for u in urls} & set(PRIMARY_HOSTS):
        return f"{HELD}a release with no primary source cited ({', '.join(PRIMARY_HOSTS)})"
    return None


def judge(s, rec):
    """(verdicts, hold): hold is None only when the rules pass, every Claim is supported and nothing spoken is unbacked."""
    if hold := rules(s, rec):
        return None, hold
    sources = {}
    for url in dict.fromkeys(c["source_url"] for c in s["claims"]):
        if not (ip := public_ip(url)):
            return None, f"{HELD}source {url} is not on a public address on port 443"
        body = fetch(url, max_bytes=SOURCE_BYTES, pin=ip)
        if body is None:
            return None, f"{HELD}could not fetch {url}"
        sources[url] = page_text(body)
    claims = [{"claim": i, "text": c["text"], "source_url": c["source_url"]} for i, c in enumerate(s["claims"], 1)]
    spoken = norm(s["hook"]) + " " + norm(s["narration"])
    text = (f"{(REPO / 'prompts/judge.md').read_text()}\nSchema:\n{json.dumps(VERDICT_SCHEMA)}\n"
            f"<narration>\n{data({'hook': s['hook'], 'narration': s['narration']})}\n</narration>\n"
            f"<claims>\n{data(claims)}\n</claims>\n<sources>\n{data([{'url': u, 'text': t} for u, t in sources.items()])}\n</sources>\n")
    v = ask("judge", text, lambda v: verdict_errors(v, claims, sources, spoken))
    if v is None:
        return None, HELD + "judge reply unusable after one retry"
    v["claims"].sort(key=lambda x: x["claim"])
    words = {"contradicted": "contradicted by its source", "unsupported": "unsupported by its source", "not_found": "not found in its source"}
    held = [f"Claim {x['claim']} {words[x['verdict']]}" + (f': "{clean(x['quote'])[:200]}"' if x["quote"].strip() else "")
            for x in v["claims"] if x["verdict"] != "supported"]
    held += [f'not backed by a Claim: "{clean(u)[:200]}"' for u in v["unbacked"]]
    return v, (HELD + "; ".join(held)) if held else None


# --- the Script file (a view of the DB)
def script_file(db, slug, title):
    row = db.execute("SELECT v.*, s.script, s.verdicts, s.hold FROM videos v JOIN scripts s USING (slug) WHERE slug = ?", (slug,)).fetchone()
    s = json.loads(row["script"] or "null")
    verdicts = {x["claim"]: x for x in json.loads(row["verdicts"] or '{"claims": []}')["claims"]}
    lines = ["---", f"title: {json.dumps(clean(title))}", f"opp_id: {row['opp_id']}", "---", f"# {clean(title)}", ""]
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
    if row["hold"]:
        lines += ["Move this file to rejected/ to reject it (add a one-word `reason:` line if you like), or to approved/ to send it back to the Script writer.", ""]
    else:
        lines += ["Move this file to approved/ to pass Gate 1, or to rejected/ to reject it (add a one-word `reason:` line if you like).", ""]
    path = QUEUE / (row["folder"] or folder_for(row["state"])) / f"{slug}.md"  # reconcile's view of where it is
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(lines))
    rewrite_frontmatter(path, row)


def main():
    check_keywords(SCRIPT_SCHEMA)
    check_keywords(VERDICT_SCHEMA)
    db = connect()
    # no transaction spans a model call or fetch; each step's UPDATE checks the state it started from
    for row in db.execute("SELECT v.slug, o.record FROM videos v JOIN opportunities o USING (opp_id) WHERE v.state = 'approved'").fetchall():
        try:
            s, hold = write(row)
        except Exception as e:  # one bad Video must not stop the others, nor be retried forever
            log(f"{row['slug']}: writer failed: {e!r}")
            s, hold = None, HELD + "the Script writer could not use this Opportunity's record"
        db.execute("INSERT OR REPLACE INTO scripts (slug, script, hold) VALUES (?, ?, ?)", (row["slug"], s and json.dumps(s), hold))
        db.execute("UPDATE videos SET state = ?, updated_at = datetime('now') WHERE slug = ? AND state = 'approved'",
                   ("flagged" if hold else "scripted", row["slug"]))
        script_file(db, row["slug"], json.loads(row["record"])["working_title"])
    for row in db.execute("""SELECT v.slug, o.record, s.script FROM videos v JOIN opportunities o USING (opp_id) JOIN scripts s USING (slug)
                             WHERE v.state = 'scripted'""").fetchall():
        try:
            verdicts, hold = judge(json.loads(row["script"]), json.loads(row["record"]))
        except Exception as e:  # e.g. a source page that isn't UTF-8
            log(f"{row['slug']}: judge failed: {e!r}")
            verdicts, hold = None, HELD + "could not judge it: a source page could not be read"
        db.execute("UPDATE scripts SET verdicts = ?, hold = ?, updated_at = datetime('now') WHERE slug = ?",
                   (verdicts and json.dumps(verdicts), hold, row["slug"]))
        db.execute("UPDATE videos SET state = ?, updated_at = datetime('now') WHERE slug = ? AND state = 'scripted'",
                   ("flagged" if hold else "judged", row["slug"]))
        script_file(db, row["slug"], json.loads(row["record"])["working_title"])


if __name__ == "__main__":
    main()
