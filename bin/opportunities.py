#!/usr/bin/env python3
"""Today's Digest entries -> scored Opportunities (plan Phase 1, Doc §B.2-§B.8). Run by bin/feed-opportunities.sh.

1. extract: the tool-less `bin/sv-claude opportunities` pass reads the entries inside <feed_items>; its reply must be
   records valid against schemas/opportunity.schema.json whose entry_ids and source URLs appear in the entries.
   An invalid reply is retried once; records still invalid are dropped and logged. A record whose source URL is
   already stored is the same story: no new row.
2. cluster: word-bigram Jaccard over title + claims against the last 30 days; >= threshold joins that Cluster.
3. enrich: free demand signals (Hacker News, GitHub stars in 7 days, YouTube search). Off-Beat records get no
   requests. A signal that can't be had is stored as null with the reason, never 0.
4. score: Doc §B.8 formula with weights from config/scoring.json; off-Beat scores 0.
5. note: the best of each new Cluster scoring >= threshold (top N a day) becomes a `proposed` Video with a file in
   VideoQueue/pending/; the daily note's Opportunities section lists the day's.
Env: see lib/svdb.py; SV_CONFIG_DIR (credential files, holds youtube-api); SV_SCORING (config, default config/scoring.json). HTTP goes through curl.
"""
import datetime, hashlib, json, math, os, pathlib, re, subprocess, sys, urllib.parse

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lib"))
from svdb import QUEUE, REPO, STATE, TODAY, connect, fetch, write_note_section
from competitors import SHORT

CFG = json.loads(pathlib.Path(os.environ.get("SV_SCORING") or REPO / "config/scoring.json").read_text())
SCHEMA = json.loads((REPO / "schemas/opportunity.schema.json").read_text())
CONFIG_DIR = pathlib.Path(os.environ.get("SV_CONFIG_DIR") or pathlib.Path.home() / ".config/signalveil")
# shortcut: a fixed list stands in for "the vendor's own site"; extend when release claims from other hosts show up
PRIMARY_HOSTS = ("github.com", "gitlab.com", "pypi.org", "npmjs.com", "huggingface.co", "arxiv.org")


def log(msg):
    print(f"opportunities: {msg}", file=sys.stderr)


def day_offset(days):
    return (datetime.date.fromisoformat(TODAY) + datetime.timedelta(days=days)).isoformat()


def canonical(url):
    """Lower-case scheme and host, no www., no utm_* parameters, fragment or trailing slash; None if unparseable."""
    try:
        u = urllib.parse.urlsplit(url.strip())
        host = (u.hostname or "").removeprefix("www.") + (f":{u.port}" if u.port else "")
    except ValueError:  # bad port or bracketed host: one hostile URL must not end the day's run
        return None
    query = urllib.parse.urlencode([(k, v) for k, v in urllib.parse.parse_qsl(u.query, keep_blank_values=True) if not k.lower().startswith("utm_")])
    return urllib.parse.urlunsplit((u.scheme.lower(), host, u.path.rstrip("/"), query, ""))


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
        sys.exit(f"opportunities: schema uses keywords this validator does not check: {sorted(unknown) or s['format']}")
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


def record_errors(rec, entries):
    """entries: {entry id: canonical URL} of today's Digest entries."""
    errs = schema_errors(SCHEMA, rec)
    if errs:
        return errs
    ids = set(rec["entry_ids"])
    errs += [f"entry_id {i} is not in the entries" for i in sorted(ids - set(entries))]
    errs += [f"claim entry_id {c['entry_id']} is not one of the record's entry_ids" for c in rec["claims"] if c["entry_id"] not in ids]
    urls = set(entries.values())
    errs += [f"source URL {u} is not in the entries" for u in rec["source_urls"] if canonical(u) not in urls]
    return errs


# --- 1. extract
def model_input(items):
    # JSON never has '<' outside strings, so escaping it keeps any item from closing <feed_items>
    data = json.dumps(items, ensure_ascii=False).replace("<", "\\u003c")
    return (f"{(REPO / 'prompts/opportunity.md').read_text()}\nSchema:\n{json.dumps(SCHEMA, indent=1)}\n"
            f"<feed_items>\n{data}\n</feed_items>\n")


def ask_model(text):
    r = subprocess.run([str(REPO / "bin/sv-claude"), "opportunities"], input=text, capture_output=True, text=True)
    if r.returncode:
        raise ValueError(f"sv-claude exited {r.returncode}: {r.stderr.strip()[:300]}")
    reply = r.stdout.strip()
    if m := re.fullmatch(r"```(?:json)?\n(.*)\n```", reply, re.S):
        reply = m.group(1)
    recs = json.loads(reply)
    if not isinstance(recs, list):
        raise ValueError("reply is not a JSON array")
    return recs


def extract(db):
    path = STATE / "entries" / f"{TODAY}.json"
    if not path.exists():
        log(f"no entries file {path}; nothing to do")
        return
    items = json.loads(path.read_text())
    entries = {e["id"]: canonical(e["url"]) for e in items if isinstance(e.get("id"), int) and isinstance(e.get("url"), str) and canonical(e["url"])}
    text, recs, bad = model_input(items), None, {}
    for attempt in (1, 2):
        try:
            recs = ask_model(text)
        except ValueError as e:
            log(f"attempt {attempt}: unusable reply ({e})")
            continue
        bad = {i: errs for i, r in enumerate(recs) if (errs := record_errors(r, entries))}
        if not bad or attempt == 2:
            break
        log(f"attempt 1: {len(bad)} invalid Opportunities; retrying once")
    if recs is None:
        sys.exit("opportunities: no usable reply after one retry")
    for i, errs in bad.items():
        title = recs[i].get("working_title") if isinstance(recs[i], dict) else None
        log(f"dropped Opportunity {i} ({title!r}): {'; '.join(errs)}")
    db.execute("BEGIN IMMEDIATE")
    for i, rec in enumerate(recs):
        if i in bad:
            continue
        urls = source_urls(rec)
        seen = [r["opp_id"] for u in urls if (r := db.execute("SELECT opp_id FROM seen_urls WHERE canonical_url = ?", (u,)).fetchone())]
        if len(seen) == len(urls) and urls:
            continue  # every URL already stored: the same story, no new row
        new = [u for u in urls if not db.execute("SELECT 1 FROM seen_urls WHERE canonical_url = ?", (u,)).fetchone()]
        seed = new[0] if new else "entries:" + ",".join(map(str, sorted(rec["entry_ids"])))
        opp_id = hashlib.sha256(seed.encode()).hexdigest()[:16]
        # a URL already stored puts it in that story's Cluster (canonical URL match comes before similarity)
        joined = db.execute("SELECT cluster_id FROM opportunities WHERE opp_id = ?", (seen[0],)).fetchone() if seen else None
        db.execute("INSERT OR IGNORE INTO opportunities (opp_id, cluster_id, entry_ids, record, score_breakdown, first_seen, updated_at) VALUES (?, ?, ?, ?, ?, ?, datetime('now'))",
                   (opp_id, joined and (joined["cluster_id"] or seen[0]),  # not yet clustered: that row's own id is its new Cluster's
                     json.dumps(rec["entry_ids"]), json.dumps(rec),
                    json.dumps({"cluster": {"joined_by": f"shared URL with {seen[0]}"}}) if joined else None, TODAY))
        db.executemany("INSERT OR IGNORE INTO seen_urls VALUES (?, ?, ?)", [(u, TODAY, opp_id) for u in new])
    db.execute("COMMIT")


# --- 2. cluster (and novelty)
def bigrams(text):
    words = re.findall(r"[a-z0-9]+", text.lower())
    return set(zip(words, words[1:])) or set(words)


def shingles(rec):
    return bigrams(" ".join([rec["working_title"], *(c["text"] for c in rec["claims"])]))


def jaccard(a, b):
    return len(a & b) / len(a | b) if a | b else 0.0


def source_urls(rec):
    return list(dict.fromkeys(canonical(u) for u in rec["source_urls"]))


def recent(db, scored_only=False):
    """(opp_id, cluster_id, first_seen, shingles) of the last novelty_days days; Scored ones only for novelty (Doc §B.8)."""
    rows = db.execute("SELECT opp_id, cluster_id, first_seen, record FROM opportunities WHERE first_seen >= ?"
                      + (" AND state = 'Scored'" if scored_only else ""), (day_offset(-CFG["novelty_days"]),)).fetchall()
    return [(r["opp_id"], r["cluster_id"], r["first_seen"], shingles(json.loads(r["record"]))) for r in rows]


def cluster(db):
    # shortcut: exact Jaccard over every recent row; MinHash/LSH only approximates this and pays off past ~50k rows
    for r in db.execute("SELECT opp_id, record FROM opportunities WHERE cluster_id IS NULL ORDER BY rowid").fetchall():
        mine = shingles(json.loads(r["record"]))
        best = max(((jaccard(mine, s), c) for o, c, _, s in recent(db) if c and o != r["opp_id"]), default=(0.0, None))
        joined = best[0] >= CFG["same_cluster_jaccard"]
        note = {"cluster": {"joined_by": f"similarity {best[0]:.2f}" if joined else f"new (closest similarity {best[0]:.2f})"}}
        db.execute("UPDATE opportunities SET cluster_id = ?, score_breakdown = ? WHERE opp_id = ?",
                   (best[1] if joined else r["opp_id"], json.dumps(note), r["opp_id"]))


def novelty(db, row):
    """(1 - max similarity to the last 30 days' Scored Opportunities, the closest one), not counting itself or
    today's members of its own Cluster."""
    mine = shingles(json.loads(row["record"]))
    sims = [(jaccard(mine, s), o) for o, c, seen, s in recent(db, scored_only=True)
            if o != row["opp_id"] and not (c == row["cluster_id"] and seen == TODAY)]
    sim, closest = max(sims, default=(0.0, None))
    return round(1 - sim, 3), closest


# --- 3. enrich: free demand signals
def get(url, headers=()):
    """GET through lib/svdb.fetch; parsed JSON or None."""
    body = fetch(url, headers)
    try:
        return None if body is None else json.loads(body)
    except ValueError:
        return None


def hn_points(urls):
    if not urls:
        return None, "no source URL"
    answers = [get("https://hn.algolia.com/api/v1/search?tags=story&restrictSearchableAttributes=url&query="
                   + urllib.parse.quote(u.split("://", 1)[1], safe="")) for u in urls]
    points = [max((h.get("points") or 0 for h in a.get("hits", [])), default=0) for a in answers if isinstance(a, dict)]
    if not points:
        return None, "hn.algolia.com: no answer"
    return max(points), f"hn.algolia.com: top story points over {len(points)} of {len(urls)} source URLs"


def gh_stars_7d(urls):
    repos = [m.groups() for u in urls if (m := re.match(r"https://github\.com/([A-Za-z0-9_.-]+)/([A-Za-z0-9_-][A-Za-z0-9_.-]*?)(?:\.git)?(?:/|$)", u))]
    if not repos:
        return None, "no GitHub repo in the sources"
    owner, name = repos[0]
    api = f"https://api.github.com/repos/{owner}/{name}"
    info = get(api)
    if not isinstance(info, dict) or not isinstance(info.get("stargazers_count"), int):
        return None, "api.github.com: no answer"
    cutoff, count, last = day_offset(-7), 0, math.ceil(info["stargazers_count"] / 100)
    # shortcut: reads at most the 3 newest pages (300 stars, the score's full mark); GitHub refuses pages past 400
    for page in range(last, max(last - 3, 0), -1):
        stars = get(f"{api}/stargazers?per_page=100&page={page}", ["Accept: application/vnd.github.star+json"])
        if not isinstance(stars, list):
            return None, "api.github.com: no answer"
        recent_stars = [s for s in stars if str(s.get("starred_at", ""))[:10] >= cutoff]
        count += len(recent_stars)
        if len(recent_stars) < len(stars):
            break
    return count, f"api.github.com: stars on {owner}/{name} since {cutoff}"


def yt_top_views(db, queries):
    if not queries:
        return None, "no search phrase", None
    key_file = CONFIG_DIR / "youtube-api"
    if not key_file.exists():
        return None, "no YouTube API key", None
    cap = CFG["youtube_search_per_day"]
    used = db.execute("SELECT n FROM api_calls WHERE day = ? AND api = 'youtube_search'", (TODAY,)).fetchone()
    if used and used["n"] >= cap:
        return None, f"YouTube daily cap reached ({cap} searches)", None
    db.execute("INSERT INTO api_calls (day, api, n) VALUES (?, 'youtube_search', 1) ON CONFLICT DO UPDATE SET n = n + 1", (TODAY,))
    key = urllib.parse.quote(key_file.read_text().strip(), safe="")
    found = get("https://www.googleapis.com/youtube/v3/search?part=id&type=video&maxResults=5&q="
                + urllib.parse.quote(queries[0], safe="") + f"&key={key}")
    if not isinstance(found, dict):
        return None, "YouTube search.list: no answer", None
    ids = [i["id"]["videoId"] for i in found.get("items", []) if re.fullmatch(r"[A-Za-z0-9_-]{6,20}", str(i.get("id", {}).get("videoId", "")))]
    results = found.get("pageInfo", {}).get("totalResults")
    if not ids:
        return 0, f"YouTube search for {queries[0]!r}: no videos", results
    stats = get(f"https://www.googleapis.com/youtube/v3/videos?part=statistics&id={','.join(ids)}&key={key}")
    if not isinstance(stats, dict):
        return None, "YouTube videos.list: no answer", results
    views = [int(v["statistics"]["viewCount"]) for v in stats.get("items", []) if str(v.get("statistics", {}).get("viewCount", "")).isdigit()]
    return max(views, default=0), f"YouTube search for {queries[0]!r}: most-viewed of the top {len(ids)}", results


def off_beat(rec):
    return rec["format_hint"] == "skip"  # the prompt's only "outside the Beat" marker


def enrich(db):
    rows = db.execute("SELECT opp_id, record FROM opportunities WHERE demand_signals IS NULL AND score IS NULL").fetchall()
    for r in sorted(rows, key=lambda r: -json.loads(r["record"])["pillar_fit"]):
        rec = json.loads(r["record"])
        if off_beat(rec):
            continue
        urls = source_urls(rec)
        signals = {}
        for name, (value, source) in (("hn_points", hn_points(urls)), ("gh_stars_7d", gh_stars_7d(urls))):
            signals[name] = {"value": value, "source": source}
        value, source, results = yt_top_views(db, rec["search_queries"])
        signals["yt_top_views"] = {"value": value, "source": source, "results": results}
        db.execute("UPDATE opportunities SET demand_signals = ?, updated_at = datetime('now') WHERE opp_id = ?", (json.dumps(signals), r["opp_id"]))


def competitor_coverage(db, rec):
    """Competitor coverage: Competitor videos of the last coverage_days on the same story, by the Cluster matcher's word-bigram
    Jaccard of the video title against the Opportunity's working title, title to title, >= coverage_jaccard (titles are short).
    Null when no Competitor is watched."""
    c = CFG["competitors"]
    if not db.execute("SELECT 1 FROM competitor_channels").fetchone():
        return {"value": None, "source": "no Competitor watched"}
    mine = bigrams(rec["working_title"])
    hits = [r["video_id"] for r in db.execute("SELECT video_id, title FROM competitor_videos WHERE published_at >= ? ORDER BY published_at DESC",
                                              (day_offset(-c["coverage_days"]),))
            if jaccard(mine, bigrams(r["title"] or "")) >= c["coverage_jaccard"]]
    return {"value": hits, "source": f"Competitor videos of the last {c['coverage_days']} days"}


def breakout(db, covered):
    """Breakout of an Opportunity: the highest views / its Competitor's median views (competitors.py's baseline) among the
    Shorts in its Competitor coverage, capped at breakout.cap. Unknown (null, with why) without coverage or a baseline above 0."""
    cap = CFG["breakout"]["cap"]
    if not covered:
        return {"value": None, "source": "no Competitor coverage"}
    best = max(((r["views"] / r["median_views"], r["video_id"]) for r in db.execute(
        f"""SELECT v.video_id, v.views, c.median_views FROM competitor_videos v JOIN competitor_channels c USING (channel_id)
        WHERE v.video_id IN ({",".join("?" * len(covered))}) AND v.views IS NOT NULL AND v.{SHORT} AND c.median_views > 0""", covered)), default=None)
    if best is None:
        return {"value": None, "source": "no Breakout baseline or Short with known views in its Competitor coverage"}
    ratio, video_id = best
    return {"value": round(min(ratio, cap), 2), "source": f"Breakout of Competitor video {video_id} (views / its Competitor's median), capped {cap}x"}


def refresh_coverage(db):
    """Competitor coverage of every enriched Opportunity of the last coverage_days, recomputed each run so a Competitor
    video published after an Opportunity was scored still marks it. Breakout, which the score uses, only until scored."""
    for r in db.execute("SELECT opp_id, record, demand_signals, score FROM opportunities WHERE demand_signals IS NOT NULL AND first_seen >= ?",
                        (day_offset(-CFG["competitors"]["coverage_days"]),)).fetchall():
        signals = json.loads(r["demand_signals"])
        signals["competitor_coverage"] = competitor_coverage(db, json.loads(r["record"]))
        if r["score"] is None:
            signals["breakout"] = breakout(db, signals["competitor_coverage"]["value"])
        db.execute("UPDATE opportunities SET demand_signals = ? WHERE opp_id = ?", (json.dumps(signals), r["opp_id"]))


# --- 3b. vidIQ demand, only where it can change the outcome
def number(v):
    return v if isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v) and v >= 0 else None


def worker(name, text):
    """stdout of bin/sv-claude <name>, or None if it failed."""
    r = subprocess.run([str(REPO / "bin/sv-claude"), name], input=text, capture_output=True, text=True)
    if r.returncode:
        log(f"{name} worker exited {r.returncode}: {r.stderr.strip()[:300]}")
        return None
    return r.stdout.strip()


def vidiq_balance():
    """vidIQ credits left, read by the balance worker; None when unreadable (callers fail closed)."""
    reply = worker("balance", "balance\n")
    if reply and re.fullmatch(r"[0-9]{1,9}", reply):
        return int(reply)
    log(f"vidIQ balance unreadable ({(reply or '')[:40]!r}); no more vidIQ calls this run")
    return None


def vidiq_measure(phrase):
    """{volume, competition} for one phrase from the enrich worker; numbers only, anything else None.
    The worker read third-party video titles, so its reply is trusted for nothing but these numbers."""
    reply = worker("enrich", phrase + "\n")
    if reply and (m := re.fullmatch(r"```(?:json)?\n(.*)\n```", reply, re.S)):
        reply = m.group(1)
    try:
        rows = json.loads(reply) if reply else []
    except ValueError:
        rows = []
    row = next((r for r in rows if isinstance(r, dict) and r.get("query") == phrase), {}) if isinstance(rows, list) else {}
    return {k: number(row.get(k)) for k in ("volume", "competition")}


def vidiq(db):
    """vidIQ keyword volume for today's new Opportunities scoring min_score..max_score on free signals, best first.
    credits_per_phrase is reserved in api_calls (the vidIQ ledger) before each call, then corrected to the balance actually
    spent (read by the balance worker before and after, never below 0). Stops at the daily cap, when the balance would fall
    below the floor, and for the rest of the run once the balance can't be read (the reservation then stands)."""
    v = CFG["vidiq"]
    rows = [r for r in db.execute("SELECT * FROM opportunities WHERE score IS NULL AND demand_signals IS NOT NULL").fetchall()
            if not off_beat(json.loads(r["record"])) and "vidiq_volume" not in json.loads(r["demand_signals"])]
    balance, asked, est = None, False, v["credits_per_phrase"]  # est: largest charge seen this run, at least credits_per_phrase
    for provisional, row in sorted(((breakdown(db, r)[0], r) for r in rows), key=lambda x: -x[0]):
        rec, signals = json.loads(row["record"]), json.loads(row["demand_signals"])
        used = (db.execute("SELECT n FROM api_calls WHERE day = ? AND api = 'vidiq_credits'", (TODAY,)).fetchone() or {"n": 0})["n"]
        reason = None
        if provisional < v["min_score"]:
            reason = f"score {provisional} on free signals is below {v['min_score']}: no vidIQ call"
        elif provisional >= v["max_score"]:
            reason = f"score {provisional} on free signals is already {v['max_score']} or more: no vidIQ call"
        elif not rec["search_queries"]:
            reason = "no search phrase"
        elif used + est > v["credits_per_day"]:
            reason = f"vidIQ daily cap reached ({used} of {v['credits_per_day']} credits, next call estimated at {est})"
        else:
            if not asked:
                asked, balance = True, vidiq_balance()
            if balance is None:
                reason = "vidIQ balance unknown: no call"
            elif balance - est < v["credit_floor"]:
                reason = f"vidIQ balance {balance} would fall below the credit floor {v['credit_floor']} (next call estimated at {est})"
        if reason:
            signals["vidiq_volume"] = {"value": None, "source": reason}
        else:
            db.execute("INSERT INTO api_calls (day, api, n) VALUES (?, 'vidiq_credits', ?) ON CONFLICT DO UPDATE SET n = n + excluded.n",
                       (TODAY, v["credits_per_phrase"]))
            phrase = rec["search_queries"][0]
            got = vidiq_measure(phrase)
            after = vidiq_balance()  # the balance after this call is the next call's before
            if after is not None:
                spent = max(0, balance - after)
                est = max(est, spent)
                db.execute("UPDATE api_calls SET n = n + ? WHERE day = ? AND api = 'vidiq_credits'", (spent - v["credits_per_phrase"], TODAY))
            balance = after
            src = f"vidIQ for {phrase!r}"
            signals["vidiq_volume"] = {"value": got["volume"], "source": f"{src}: keyword volume", "competition": got["competition"]}
        db.execute("UPDATE opportunities SET demand_signals = ?, updated_at = datetime('now') WHERE opp_id = ?", (json.dumps(signals), row["opp_id"]))


# --- 4. score (Doc §B.8)
def domain(url):
    host = urllib.parse.urlsplit(url).hostname or ""
    return ".".join(host.split(".")[-2:])  # shortcut: last two labels; wrong for co.uk-style suffixes


def breakdown(db, row):
    """(total, parts) of the Doc §B.8 formula for an on-Beat row, from its stored demand signals; writes nothing."""
    w, full = CFG["weights"], CFG["log_full_at"]
    rec = json.loads(row["record"])
    signals = json.loads(row["demand_signals"] or "{}")
    present = {k: s for k, s in signals.items() if s["value"] is not None and k in full}
    norm = [min(1.0, math.log10(1 + s["value"]) / math.log10(1 + full[k])) for k, s in present.items()]
    demand = sum(norm) / len(norm) if norm else None
    urls = source_urls(rec)
    domains = {domain(u) for u in urls}
    primary = sorted({domain(u) for u in urls} & set(PRIMARY_HOSTS))
    proof = int(len(domains) >= 2 and (primary or not rec["is_release_claim"]))
    nov, closest = novelty(db, row)
    parts = {
        "pillar_fit": {"value": rec["pillar_fit"], "points": w["pillar_fit"] * rec["pillar_fit"] / 10},
        "demand": {"value": None if demand is None else round(demand, 3), "points": w["demand"] * (demand or 0),
                   "from": [s["source"] for s in present.values()],
                   **({"note": "unknown: no demand signal answered; the other terms are rescaled to 100"} if demand is None else {})},
        "novelty": {"value": nov, "points": w["novelty"] * nov, "closest": closest},
        "visual_potential": {"value": rec.get("visual_potential", 0), "points": w["visual_potential"] * rec.get("visual_potential", 0) / 10},
        "proof": {"value": proof, "points": w["proof"] * proof, "note": f"{len(domains)} domains" + (f", release claim, primary: {primary or 'none'}" if rec["is_release_claim"] else "")},
    }
    total = sum(p["points"] for p in parts.values())
    if demand is None:  # unknown demand must not sink a good idea (spec story 8): judge it on what is known
        total *= 100 / (100 - w["demand"])
    return round(total, 1), parts


def score(db):
    for row in db.execute("SELECT * FROM opportunities WHERE score IS NULL").fetchall():
        if off_beat(json.loads(row["record"])):
            db.execute("UPDATE opportunities SET score = 0.0, score_breakdown = ?, state = 'Archived', updated_at = datetime('now') WHERE opp_id = ?",
                       (json.dumps({"off_beat": "format_hint skip: outside the Beat, scored 0 without demand checks"}), row["opp_id"]))
            continue
        total, parts = breakdown(db, row)
        parts["cluster"] = json.loads(row["score_breakdown"] or "{}").get("cluster")  # how it joined its Cluster
        parts["weights"] = CFG["changed"]
        db.execute("UPDATE opportunities SET score = ?, score_breakdown = ?, state = ?, updated_at = datetime('now') WHERE opp_id = ?",
                   (total, json.dumps(parts), "Scored" if total >= CFG["threshold"] else "Idea", row["opp_id"]))


# --- 5. proposed Videos and the daily note
def slug_for(rec, opp_id):
    return (re.sub(r"[^a-z0-9]+", "-", rec["working_title"].lower()).strip("-")[:50].strip("-") or "opportunity") + "-" + opp_id[:6]


def pending_file(row):
    rec, parts = json.loads(row["record"]), json.loads(row["score_breakdown"])
    lines = ["---", f"title: {json.dumps(clean(rec['working_title']))}", f"opp_id: {row['opp_id']}", f"score: {row['score']}", "state: proposed", "---",
             f"# {clean(rec['working_title'])}", "",
             f"Opportunity score {row['score']}: " + ", ".join(f"{k.replace('_', ' ')} {round(p['points'], 1)}" for k, p in parts.items() if isinstance(p, dict) and "points" in p), "",
             "## Claims", *(f"- {clean(c['text'])}" for c in rec["claims"]), "",
             "## Sources", *(f"- {u}" for u in rec["source_urls"]), "",
             f"Security angle: {clean(rec['security_angle'])}", "",
             "Move this file to approved/ to pick it, or to rejected/ to reject it (add a one-word `reason:` line if you like).", ""]
    return "\n".join(lines)


def show(db):
    shown_today = "SELECT o.*, v.slug FROM opportunities o JOIN videos v ON v.opp_id = o.opp_id WHERE o.first_seen = ? ORDER BY o.score DESC"
    room = CFG["show_top"] - len(db.execute(shown_today, (TODAY,)).fetchall())
    candidates = db.execute("""SELECT * FROM opportunities o WHERE first_seen = ? AND score >= ? AND NOT EXISTS
        (SELECT 1 FROM videos v JOIN opportunities o2 ON o2.opp_id = v.opp_id WHERE o2.cluster_id = o.cluster_id)
        ORDER BY score DESC""", (TODAY, CFG["threshold"])).fetchall()
    clusters = set()
    for row in candidates:
        if room <= 0 or row["cluster_id"] in clusters:
            continue
        clusters.add(row["cluster_id"])
        room -= 1
        slug = slug_for(json.loads(row["record"]), row["opp_id"])
        db.execute("INSERT OR IGNORE INTO videos (slug, state, opp_id) VALUES (?, 'proposed', ?)", (slug, row["opp_id"]))
    # files after rows; a row whose file never got written (crash in between) gets it on the next run
    for row in db.execute("SELECT o.*, v.slug FROM opportunities o JOIN videos v ON v.opp_id = o.opp_id WHERE v.state = 'proposed' AND v.folder IS NULL").fetchall():
        if not list(QUEUE.glob(f"*/{row['slug']}.md")):
            f = QUEUE / "pending" / f"{row['slug']}.md"
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_text(pending_file(row))
    shown = db.execute(shown_today, (TODAY,)).fetchall()
    out = ["## Opportunities", ""]
    for n, row in enumerate(shown, 1):
        rec = json.loads(row["record"])
        links = ", ".join(f"[{urllib.parse.urlsplit(u).hostname}]({u})" for u in rec["source_urls"])
        covered = (json.loads(row["demand_signals"] or "{}").get("competitor_coverage") or {}).get("value")
        seen_by = f" · Competitor coverage: {len(covered)} Competitor video{'s' * (len(covered) > 1)}" if covered else ""
        out.append(f"{n}. **{row['score']:.0f}** [[{row['slug']}]] {clean(rec['working_title'])} · {links}{seen_by}")
    if not shown:
        out.append(f"- none scored {CFG['threshold']} or more today")
    write_note_section("opportunities", out)


def main():
    check_keywords(SCHEMA)
    db = connect()
    extract(db)
    cluster(db)
    enrich(db)
    refresh_coverage(db)
    vidiq(db)
    score(db)
    show(db)


if __name__ == "__main__":
    main()
