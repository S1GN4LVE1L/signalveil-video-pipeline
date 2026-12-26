#!/usr/bin/env python3
"""Picked Opportunities -> Scripts checked by the Gate 1 judge (plan Phases 2 and 4, issues #6 and #22).

1. write: each `approved` Video gets a Script from the tool-less `bin/sv-claude script` pass, whose only input is its
   Opportunity's validated record. The reply must match schemas/script.schema.json, cite every one of the record's Claims
   (by number) with one of its source URLs, and say each of its `people` and `terms` in the hook or narration; it is
   retried once. Claim words come from the Opportunity and each Claim's on-screen source tag from its URL, never the model.
   Its Shot list (#8) must use config/shots.json templates for their own types (lib/shotlist.py); Higgsfield Shots over 20%
   of the runtime Hold it. Then the Video is `scripted`.
2. judge: plain rule checks first (cited sources are https links on at least 2 independent domains; a release Opportunity
   cites a primary source), then plain code fetches only the URLs the Script cites (public addresses on port 443, pinned;
   byte-capped download, text capped), and the tool-less `bin/sv-claude judge` pass gives one verdict per Claim with a quote from its source, and lists any statement
   of the hook or narration that no Claim backs (schemas/verdicts.schema.json; quotes and statements must be found verbatim).
   An unusable reply is retried once. All supported, nothing unbacked: `judged`, waiting at Gate 1. Anything else: `flagged`
   (Held, GLOSSARY), with why in videos.hold, which reconcile shows in Attention.
Scripts stored before #22 lack outline, people, terms and source tags; they are read with .get. The Script file is
rewritten in place; reconcile moves it (ADR 0002). Env: see lib/svdb.py.
"""
import html, json, os, pathlib, re, subprocess, sys, urllib.parse

sys.dont_write_bytecode = True  # importing bin/reconcile.py must leave no __pycache__ in bin/
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lib"))
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from svdb import PRIMARY_HOSTS, QUEUE, REPO, check_keywords, clean, cluster_sources, connect, domain, fetch, public_ip, schema_errors
from reconcile import folder_for, rewrite_frontmatter
from shotlist import HF, TEMPLATES, higgsfield_share, renderer, shot_errors

SCRIPT_SCHEMA = json.loads((REPO / "schemas/script.schema.json").read_text())
VERDICT_SCHEMA = json.loads((REPO / "schemas/verdicts.schema.json").read_text())
SOURCE_CHARS = 6000  # per source page, after stripping HTML
SOURCE_BYTES = 1_000_000  # the download stops here
HELD = "Script Held before Gate 1: "
VERDICT_WORDS = {"supported": "supported by its source", "contradicted": "contradicted by its source",
                 "unsupported": "unsupported by its source", "not_found": "not found in its source"}


def log(msg):
    print(f"scripts: {msg}", file=sys.stderr)


def untrusted_json(obj):
    # JSON never has '<' outside strings, so escaping it keeps any third-party text from closing its tag
    return json.dumps(obj, ensure_ascii=False).replace("<", "\\u003c")


def ask(worker, schema, errors, **tagged):
    """The parsed reply of the tool-less worker to prompts/<worker>.md, its schema and each tagged value as untrusted JSON,
    retried once; None if both replies were unusable. errors(reply) lists what is wrong with a parsed reply."""
    text = f"{(REPO / f'prompts/{worker}.md').read_text()}\nSchema:\n{json.dumps(schema)}\n"
    text += "".join(f"<{tag}>\n{untrusted_json(value)}\n</{tag}>\n" for tag, value in tagged.items())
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


def norm(text):
    return re.sub(r"\s+", " ", text).strip()


def spoken(s):
    return norm(s["hook"]) + " " + norm(s["narration"])


# --- 1. write
def script_errors(s, rec):
    errs = schema_errors(SCRIPT_SCHEMA, s)
    if errs:
        return errs
    cited = {c["claim"] for c in s["claims"]}
    errs += [f"Claim {c['claim']} is not one of the Opportunity's" for c in s["claims"] if c["claim"] > len(rec["claims"])]
    errs += [f"source {c['source_url']} is not one of the Opportunity's" for c in s["claims"] if c["source_url"] not in rec["source_urls"]]
    errs += [f"Claim {n} is not cited" for n in range(1, len(rec["claims"]) + 1) if n not in cited]
    # #9 checks the Voiceover's transcript against these, so each must be said
    errs += [f"{w!r} is not said in the hook or narration" for w in s["people"] + s["terms"] if norm(w) not in spoken(s)]
    return errs + shot_errors(s["shots"], len(rec["claims"]))


def write(rec, _script):
    """(Script, why it is Held or None)."""
    numbered = {"working_title": rec["working_title"], "pillar": rec["pillar"], "format_hint": rec["format_hint"],
                "claims": [{"claim": i, "text": c["text"]} for i, c in enumerate(rec["claims"], 1)],
                "source_urls": rec["source_urls"], "security_angle": rec["security_angle"]}
    templates = {k: {"type": t["type"], "slots": t["slots"]} for k, t in TEMPLATES.items()}
    s = ask("script", SCRIPT_SCHEMA, lambda s: script_errors(s, rec), opportunity=numbered, templates=templates)
    if s is None:
        return None, "Script writer reply unusable after one retry"
    words = [c["text"] for c in rec["claims"]]
    for c in s["claims"]:  # the Opportunity's words and the source's own host, never the writer's
        c["text"] = words[c["claim"] - 1]
        c["source_tag"] = (urllib.parse.urlsplit(c["source_url"]).hostname or "").removeprefix("www.")
    if (share := higgsfield_share(s["shots"])) > HF["max_share"]:  # spec story 31, before Gate 1 and any spend
        return s, f"Higgsfield Shots are {share:.0%} of its runtime, over {HF['max_share']:.0%}"
    return s, None


# --- 2. judge
def page_text(body):
    body = re.sub(r"(?is)<(script|style)\b.*?</\1\s*>", " ", body)
    # a tag starts with a letter, / or !: "<10 ms" in a README is text
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[/!a-zA-Z][^>]*>", " ", body))).strip()[:SOURCE_CHARS]


def read_source(url):
    """A cited page's body, or None. A GitHub repo's own page is mostly menus within SOURCE_CHARS, so its README is read
    instead; the page itself when there is no README.md."""
    repo = re.fullmatch(r"https://github\.com/([\w.-]+/[\w.-]+?)(?:\.git)?/?", url)
    for u in ([f"https://raw.githubusercontent.com/{repo[1]}/HEAD/README.md"] if repo else []) + [url]:
        if (ip := public_ip(u)) and (body := fetch(u, max_bytes=SOURCE_BYTES, pin=ip)) is not None:
            return body
    return None


def verdict_errors(reply, claims, sources, said):
    errs = schema_errors(VERDICT_SCHEMA, reply)
    if errs:
        return errs
    v = reply["claims"]
    if sorted(x["claim"] for x in v) != list(range(1, len(claims) + 1)):
        return ["not exactly one verdict per Claim"]
    errs += [f"unbacked statement not in the hook or narration: {u[:80]}" for u in reply["unbacked"] if norm(u) not in said]
    page = {c["claim"]: sources[c["source_url"]] for c in claims}
    for x in v:
        quote, source = norm(x["quote"]), page[x["claim"]]
        if x["verdict"] != "not_found" and not quote:
            errs.append(f"Claim {x['claim']}: no quote")
        elif quote and quote not in source:
            errs.append(f"Claim {x['claim']}: quote is not in its source")
    return errs


def verdict_text(x):
    """A verdict in Founder words, with its quote."""
    return VERDICT_WORDS[x["verdict"]] + (f': "{clean(x["quote"])[:200]}"' if x["quote"].strip() else "")


def rules(s, rec):
    """Gate 1 rule checks in plain code, before any fetch: why the Script is Held, or None."""
    urls = list(dict.fromkeys(c["source_url"] for c in s["claims"]))
    for url in urls:
        if not re.fullmatch(r"https://[^\s\"\\<>]+", url):  # quoted into curl's -K config
            return f"source {clean(url)[:200]} is not a plain https link"
    if len({domain(u) for u in urls}) < 2:
        return "its sources are on fewer than 2 independent domains"
    # primary source: a cited URL on PRIMARY_HOSTS (code or paper hosts), as in the Opportunity score's proof term
    if rec["is_release_claim"] and not {domain(u) for u in urls} & set(PRIMARY_HOSTS):
        return f"a release with no primary source cited ({', '.join(PRIMARY_HOSTS)})"
    return None


def judge(rec, s):
    """(verdicts, why it is Held or None): None only when the rules pass, every Claim is supported and nothing spoken is unbacked."""
    if hold := rules(s, rec):
        return None, hold
    sources = {}
    for url in dict.fromkeys(c["source_url"] for c in s["claims"]):
        if not public_ip(url):
            return None, f"source {url} is not on a public address on port 443"
        body = read_source(url)
        if body is None:
            return None, f"could not fetch {url}"
        sources[url] = page_text(body)
    claims = [{"claim": i, "text": c["text"], "source_url": c["source_url"]} for i, c in enumerate(s["claims"], 1)]
    said = spoken(s)
    v = ask("judge", VERDICT_SCHEMA, lambda v: verdict_errors(v, claims, sources, said),
            narration={"hook": s["hook"], "narration": s["narration"]}, claims=claims,
            sources=[{"url": u, "text": t} for u, t in sources.items()])
    if v is None:
        return None, "judge reply unusable after one retry"
    v["claims"].sort(key=lambda x: x["claim"])
    held = [f"Claim {x['claim']} {verdict_text(x)}" for x in v["claims"] if x["verdict"] != "supported"]
    held += [f'not backed by a Claim: "{clean(u)[:200]}"' for u in v["unbacked"]]
    return v, "; ".join(held) or None


# --- the Script file (a view of the DB)
def script_file(db, slug, rec):
    row = db.execute("SELECT v.*, s.script, s.verdicts FROM videos v JOIN scripts s USING (slug) WHERE slug = ?", (slug,)).fetchone()
    s = json.loads(row["script"] or "null")
    verdicts = {x["claim"]: x for x in json.loads(row["verdicts"] or '{"claims": []}')["claims"]}
    title = clean(rec.get("working_title", slug))
    lines = ["---", f"title: {json.dumps(title)}", f"opp_id: {row['opp_id']}"]
    lines += [f"{k}: {clean(rec[k])}" for k in ("pillar", "format_hint") if k in rec]
    # JSON lists: valid YAML, one line each, so model text can't start a line of its own
    lines += [f"{k}: {json.dumps([clean(w) for w in s[k]], ensure_ascii=False)}" for k in ("people", "terms") if k in (s or {})]
    lines += ["---", f"# {title}", ""]
    if row["hold"]:
        lines += [clean(row["hold"]), ""]
    if s:
        # quoted or bulleted: a model line must never read as a `reason:` or frontmatter line
        lines += ["## Hook", "> " + clean(s["hook"]), ""]
        if "outline" in s:
            lines += ["## Outline", *("- " + clean(point) for point in s["outline"]), ""]
        lines += ["## Narration", "> " + clean(s["narration"]), ""]
        if "shots" in s:
            lines += ["## Shot list", *(f"{i}. {sh['type']}, {sh['duration_s']} s, {renderer(sh['type'])}: {clean(sh['template_id'])} "
                                        + clean(json.dumps(sh["slots"], ensure_ascii=False)) for i, sh in enumerate(s["shots"], 1)), ""]
        lines += ["## Claims"]
        for i, c in enumerate(s["claims"], 1):
            tag = f"; on screen: {clean(c['source_tag'])}" if "source_tag" in c else ""
            judged = f" {verdict_text(verdicts[i])}" if i in verdicts else ""
            lines.append(f"{i}. {clean(c['text'])} (source: {c['source_url']}{tag}){judged}")
        lines.append("")
    if row["hold"]:
        lines += ["Move this file to rejected/ to reject it (add a one-word `reason:` line if you like), or to approved/ to send it back to the Script writer.", ""]
    else:
        lines += ["Move this file to approved/ to pass Gate 1, or to rejected/ to reject it (add a one-word `reason:` line if you like).", ""]
    path = QUEUE / (row["folder"] or folder_for(row["state"])) / f"{slug}.md"  # reconcile's view of where it is
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(lines))
    rewrite_frontmatter(path, row)


# each step: (state it takes, state it leaves when nothing is Held, the step, how it stores its result, why it is Held if it raises)
STEPS = (
    ("approved", "scripted", write, "INSERT OR REPLACE INTO scripts (slug, script) VALUES (:slug, :out)",  # wipes old verdicts
     "the Script writer could not use this Opportunity's record"),
    ("scripted", "judged", judge, "UPDATE scripts SET verdicts = :out, updated_at = datetime('now') WHERE slug = :slug",
     "could not judge it: a source page could not be read"),
)


def advance(db, state, done, step, store, failed):
    """Runs step(record, Script) for each Video in state, stores its result and moves it to done, or Holds it."""
    for row in db.execute("""SELECT v.slug, v.opp_id, o.record, s.script FROM videos v JOIN opportunities o USING (opp_id)
                             LEFT JOIN scripts s USING (slug) WHERE v.state = ?""", (state,)).fetchall():
        slug, rec = row["slug"], json.loads(row["record"])
        os.environ["SV_SLUG"] = slug  # sv-claude logs it with each model call
        try:
            rec["source_urls"] = cluster_sources(db, row["opp_id"])  # #40: the writer, its check and Gate 1 see the Cluster's sources
            out, hold = step(rec, json.loads(row["script"] or "null"))
        except Exception as e:  # one bad Video (a broken record, a page that isn't UTF-8) must not stop the others
            log(f"{slug}: {step.__name__} failed: {e!r}")
            out, hold = None, failed
        db.execute(store, {"slug": slug, "out": out and json.dumps(out)})
        # no transaction spans a model call or fetch: the UPDATE checks the state the step started from
        db.execute("UPDATE videos SET state = ?, hold = ?, updated_at = datetime('now') WHERE slug = ? AND state = ?",
                   ("flagged" if hold else done, hold and HELD + hold, slug, state))
        script_file(db, slug, rec)


def main():
    check_keywords(SCRIPT_SCHEMA)
    check_keywords(VERDICT_SCHEMA)
    for t in TEMPLATES.values():
        check_keywords(t["slots"])
    db = connect()
    for step in STEPS:
        advance(db, *step)


if __name__ == "__main__":
    main()
