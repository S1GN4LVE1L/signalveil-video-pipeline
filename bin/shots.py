#!/usr/bin/env python3
"""Gate 1-approved Shot lists -> Higgsfield Stills, the Founder's approval, then animations (plan Phase 5, issue #8;
plans/issue-8-shots.md).

1. Stills: each `gate1_approved` Video that has its Voiceover (voice.py needs that state first) gets one Still per Higgsfield
   Shot (hook, broll, thumbnail plate) from the `bin/sv-claude production` worker, whose only input is the Shot's
   template prompt rebuilt from config and the DB (its .gate rule checks it). The Stills are listed in the Video's file and
   the Video waits as `stills_pending`; a Video with no Higgsfield Shot goes straight to `producing`.
2. The Founder moves the file to approved/ (reconcile: `stills_approved`); then each hook and broll Still is animated, and
   the Video is `producing` (Shots made, waiting for the checks). Local Shots are rendered by Remotion at assembly.
Each call is priced from config, checked against the per-Short, daily and monthly caps, reserved in api_calls
(`higgsfield_credits`) and logged in `spend`, corrected to the credits the reply names. At most 3 attempts per Shot and
step; after that, or past the per-Short cap, the Shot falls back to a local card. Both write Attention (SHOTS-<slug>), as
does a daily or monthly cap, which leaves the Video waiting for the next run. Result URLs go through the SSRF guard.
Media goes to $SV_MEDIA_DIR/<slug>/. Env: see lib/svdb.py, SV_SCORING, SV_SHOTS.
"""
import json, os, pathlib, re, sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lib"))
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from svdb import MEDIA, QUEUE, TODAY, clean, connect, fetch, public_ip, worker
from reconcile import folder_for
from shotlist import ANIMATED, HF, HIGGSFIELD, num, price, renderer, shot_errors, worker_input

UUID = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")
FELL_BACK = "is a local card instead of Higgsfield"
OVER = "over"
WAITS = "Higgsfield waits: "
IN_PRODUCTION = ("gate1_approved", "stills_pending", "stills_approved", "producing")


def log(msg):
    print(f"shots: {msg}", file=sys.stderr)


def attention(db, slug, message):
    db.execute("INSERT OR IGNORE INTO attention (slug, message) VALUES (?, ?)", (f"SHOTS-{slug}", message))


def total(db, sql, *args):
    return db.execute(sql, args).fetchone()[0] or 0


def over_cap(db, slug, est):
    """(cap, message) for the first cap a call of est credits would cross, or None."""
    short = total(db, "SELECT sum(credits) FROM spend WHERE slug = ?", slug)
    day = total(db, "SELECT sum(n) FROM api_calls WHERE api = 'higgsfield_credits' AND day = ?", TODAY)
    month = total(db, "SELECT sum(n) FROM api_calls WHERE api = 'higgsfield_credits' AND day LIKE ?", TODAY[:7] + "-%")
    for cap, used, limit in (("per-Short", short, HF["credits_per_short"]), ("daily", day, HF["credits_per_day"]),
                             ("monthly", month, HF["credits_per_month"])):
        if used + est > limit:
            return cap, f"{cap} cap reached ({num(used)} of {num(limit)} credits used, next call {num(est)})"
    return None


def book(db, credits):
    db.execute("INSERT INTO api_calls (day, api, n) VALUES (?, 'higgsfield_credits', ?) ON CONFLICT DO UPDATE SET n = n + excluded.n",
               (TODAY, credits))


def call(db, slug, n, step, shot, still_job, out):
    """One reserved, logged Production worker call: the job id when its result is saved at out, OVER when Higgsfield's
    quote was above the price given (nothing generated, nothing charged), else None."""
    est = price(step, shot)
    spend_id = db.execute("INSERT INTO spend (slug, shot, step, credits) VALUES (?, ?, ?, ?)", (slug, n, step, est)).lastrowid
    book(db, est)
    reply = worker("production", worker_input(step, shot, still_job))
    try:  # the reply's first {...}: a model may fence it or add a sentence
        got = json.loads(re.search(r"\{.*\}", reply or "", re.S).group(0))
        got = got if isinstance(got, dict) else {}
    except (ValueError, AttributeError):
        got = {}
    credits = got.get("credits")
    job, url = got.get("job_id"), got.get("url")
    job = job if isinstance(job, str) and UUID.fullmatch(job) else None
    if got.get("error") == "over cap" and not job:  # quoted, not generated: no charge, and retrying quotes the same
        db.execute("DELETE FROM spend WHERE id = ?", (spend_id,))
        book(db, -est)
        log(f"{slug} Shot {n} {step}: Higgsfield quoted {str(credits)[:20]}, over the {num(est)} given")
        return OVER
    if isinstance(credits, (int, float)) and not isinstance(credits, bool) and credits >= 0:  # else the reservation stands
        db.execute("UPDATE spend SET credits = ? WHERE id = ?", (credits, spend_id))
        book(db, credits - est)
    db.execute("UPDATE spend SET job_id = ? WHERE id = ?", (job, spend_id))
    if not (job and isinstance(url, str) and re.fullmatch(r"https://[^\s\"\\<>]+", url) and (ip := public_ip(url))):
        log(f"{slug} Shot {n} {step}: unusable reply: {(reply or '')[:200]!r}")
        return None
    body = fetch(url, max_bytes=HF["max_bytes"], pin=ip, binary=True)
    if not body:
        log(f"{slug} Shot {n} {step}: could not fetch {url} (or it is over {HF['max_bytes']} bytes)")
        return None
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(body)
    return job


def make(db, slug, n, step, shot):
    """Makes one Shot's Still or animation: True when made, False when it fell back, None when a cap makes it wait."""
    still = db.execute("SELECT still_job FROM shots WHERE slug = ? AND n = ?", (slug, n)).fetchone()["still_job"]
    out = MEDIA / slug / (f"shot-{n}-still.png" if step == "still" else f"shot-{n}.mp4")
    # spec story 34: at most 3 attempts per Shot, its Still and animation together
    while (tries := total(db, "SELECT count(*) FROM spend WHERE slug = ? AND shot = ?", slug, n)) < HF["max_attempts"]:
        if capped := over_cap(db, slug, price(step, shot)):
            if capped[0] != "per-Short":  # a new day or month frees it
                wait(db, slug, f"{WAITS}{capped[1]}; tried again on the next run")
                return None
            return fall_back(db, slug, n, shot, capped[1])
        job = call(db, slug, n, step, shot, still, out)
        if job == OVER:
            return fall_back(db, slug, n, shot, f"Higgsfield's {step} price is over the {num(price(step, shot))} credits in config")
        if job:
            if step == "still":
                db.execute("UPDATE shots SET still_job = ?, still_file = ? WHERE slug = ? AND n = ?", (job, str(out), slug, n))
            else:
                db.execute("UPDATE shots SET clip_file = ? WHERE slug = ? AND n = ?", (str(out), slug, n))
            return True
    return fall_back(db, slug, n, shot, f"{tries} attempts used, the last {step} failed")


def wait(db, slug, message):
    """One open wait item per Video, kept current, never a new one each run (reconcile runs every 15 minutes)."""
    if not db.execute("UPDATE attention SET message = ? WHERE slug = ? AND message LIKE ? AND resolved_at IS NULL",
                      (message, f"SHOTS-{slug}", WAITS + "%")).rowcount:
        attention(db, slug, message)


def fall_back(db, slug, n, shot, why):
    db.execute("UPDATE shots SET renderer = 'local', fallback = ? WHERE slug = ? AND n = ?", (why, slug, n))
    attention(db, slug, f"Shot {n} ({shot['type']}) {FELL_BACK}: {why}")
    return False


def note(db, row, shots):
    """The `## Stills` section of the Video's file: each Shot, its Still or why it fell back, and the Founder's way on."""
    path = QUEUE / (row["folder"] or folder_for(row["state"])) / f"{row['slug']}.md"
    if not path.is_file():
        return
    text = path.read_text().split("\n## Stills\n")[0]
    text = "\n".join(l for l in text.split("\n") if not l.startswith("Move this file to ")).rstrip("\n")
    lines = ["", "", "## Stills"]
    for r in db.execute("SELECT * FROM shots WHERE slug = ? ORDER BY n", (row["slug"],)):
        sh = shots[r["n"] - 1]
        what = (f"local card ({clean(r['fallback'])})" if r["fallback"] else
                f"![Still]({pathlib.Path(r['still_file']).as_uri()})" if r["still_file"] else r["renderer"])
        lines.append(f"{r['n']}. {sh['type']}, {sh['duration_s']} s: {what}")
    state = db.execute("SELECT state FROM videos WHERE slug = ?", (row["slug"],)).fetchone()["state"]
    if state == "stills_pending":
        lines += ["", "Move this file to approved/ to approve the Stills and animate them, or to rejected/ to reject the Video "
                      "(add a one-word `reason:` line if you like)."]
    path.write_text(text + "\n".join(lines) + "\n")


def advance(db, row, step):
    """Runs step for every Higgsfield Shot still needing it; moves the Video on when none is left waiting."""
    slug = row["slug"]
    shots = json.loads(row["script"]).get("shots")
    if not shots or (errs := shot_errors(shots, len(json.loads(row["script"])["claims"]))):
        attention(db, slug, "Shot list unusable: " + ("the Script has none" if not shots else clean("; ".join(errs))[:300]))
        return
    db.executemany("INSERT OR IGNORE INTO shots (slug, n, renderer) VALUES (?, ?, ?)",
                   [(slug, n, renderer(s["type"])) for n, s in enumerate(shots, 1)])
    kinds = HIGGSFIELD if step == "still" else ANIMATED
    waiting = False
    for r in db.execute("SELECT n FROM shots WHERE slug = ? AND fallback IS NULL AND "
                        + ("still_file IS NULL" if step == "still" else "clip_file IS NULL"), (slug,)).fetchall():
        if shots[r["n"] - 1]["type"] in kinds:
            waiting |= make(db, slug, r["n"], step, shots[r["n"] - 1]) is None
    if waiting:
        return
    db.execute("UPDATE attention SET resolved_at = datetime('now') WHERE slug = ? AND message NOT LIKE ? AND resolved_at IS NULL",
               (f"SHOTS-{slug}", f"%{FELL_BACK}%"))  # what made it wait is over; fallbacks stay shown while it is produced
    stills = total(db, "SELECT count(*) FROM shots WHERE slug = ? AND still_file IS NOT NULL AND fallback IS NULL", slug)
    done = "stills_pending" if step == "still" and stills else "producing"
    db.execute("UPDATE videos SET state = ?, updated_at = datetime('now') WHERE slug = ? AND state = ?", (done, slug, row["state"]))
    note(db, row, shots)
    log(f"{slug}: {done}")


def main():
    db = connect()
    db.execute(f"""UPDATE attention SET resolved_at = datetime('now') WHERE slug GLOB 'SHOTS-*' AND resolved_at IS NULL
                   AND substr(slug, 7) NOT IN (SELECT slug FROM videos WHERE state IN {IN_PRODUCTION})""")
    for state, step, extra in (("gate1_approved", "still", " AND v.slug IN (SELECT slug FROM voiceovers)"),
                               ("stills_approved", "animation", "")):
        for row in db.execute("""SELECT v.slug, v.state, v.folder, s.script FROM videos v JOIN scripts s USING (slug)
                                 WHERE v.state = ? AND s.script IS NOT NULL""" + extra, (state,)).fetchall():
            os.environ["SV_SLUG"] = row["slug"]  # sv-claude logs it with each model call
            try:
                advance(db, row, step)
            except Exception as e:  # one bad Video must not stop the others
                log(f"{row['slug']}: {e!r}")
                attention(db, row["slug"], f"Shots failed: {clean(repr(e))[:200]}; tried again on the next run")


if __name__ == "__main__":
    main()
