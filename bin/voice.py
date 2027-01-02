#!/usr/bin/env python3
"""Gate 1-approved Scripts -> Voiceovers (plan Phase 6, issue #7; plans/issue-7-voiceover.md).

bin/voice.py: each `gate1_approved` Video without a Voiceover is read by vidIQ in one fixed voice (River) through the
`bin/sv-claude voice` worker, whose only input is the approved hook and narration (its .gate rule checks that against the DB).
Credits are reserved in api_calls before the call and corrected to what the balance actually dropped by. Plain code
downloads the MP3 (SSRF guard, byte cap). If vidIQ fails, or the daily cap or credit floor would be crossed, Kokoro
(af_heart) renders the final voice instead, and the reason is recorded. With voice.provider "kokoro" in config/scoring.json
it does so for every Video and vidIQ is never called. If Kokoro fails too, Attention, and the next
run tries again.
bin/voice.py --draft <slug>: a Kokoro-only Draft voice of an approved narration; no worker, no credits, nothing recorded.
Media goes to $SV_MEDIA_DIR/<slug>/. The Video's state is unchanged (#8 Shots moves it on). Env: see lib/svdb.py, and
SV_KOKORO (the kokoro CLI), SV_SCORING.
"""
import json, math, os, pathlib, re, subprocess, sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lib"))
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from svdb import MEDIA, QUEUE, REPO, TODAY, connect, fetch, public_ip, voice_text, vidiq_balance, worker
from reconcile import folder_for

CFG = json.loads(pathlib.Path(os.environ.get("SV_SCORING") or REPO / "config/scoring.json").read_text())
VOICE, VIDIQ = CFG["voice"], CFG["vidiq"]
KOKORO = os.environ.get("SV_KOKORO") or str(pathlib.Path.home() / ".local/share/signalveil/kokoro/bin/kokoro")
KOKORO_TIMEOUT = int(os.environ.get("SV_KOKORO_TIMEOUT") or 900)  # seconds; CPU-only Kokoro takes about a minute per Short
UNSAYABLE = re.compile(r"[\[\]<>{}\x00-\x1f\x7f]")  # vidIQ acts out [tags]; the voice worker's input rule refuses the rest
FAILED = "voiceover failed: "


def log(msg):
    print(f"voice: {msg}", file=sys.stderr)


def kokoro(text, out):
    """Renders text with the fixed Kokoro voice to out (WAV); True on success."""
    out.parent.mkdir(parents=True, exist_ok=True)
    src = out.with_suffix(".txt")
    src.write_text(text)
    try:
        r = subprocess.run([KOKORO, "-m", VOICE["kokoro_voice"], "-o", str(out), "-i", str(src)], capture_output=True, text=True,
                           timeout=KOKORO_TIMEOUT)
    except (OSError, subprocess.TimeoutExpired) as e:
        log(f"Kokoro failed to run: {e}")
        return False
    finally:
        src.unlink()
    if r.returncode or not out.is_file():
        log(f"Kokoro exited {r.returncode}: {' '.join(r.stderr.split())[-300:]}")
        return False
    return True


def vidiq_mp3(narration, out):
    """vidIQ's MP3 of the narration saved to out; True on success. The reply names only a URL, fetched by plain code."""
    reply = worker("voice", f"voice {VOICE['vidiq_voice']}\n{narration}\n")
    try:  # the reply's first {...}: a model may fence it or add a sentence
        url = json.loads(re.search(r"\{.*\}", reply or "", re.S).group(0))["audio_url"]
    except (ValueError, KeyError, TypeError, AttributeError):
        log(f"voice worker reply unusable: {(reply or '')[:200]!r}")
        return False
    if not (isinstance(url, str) and re.fullmatch(r"https://[^\s\"\\<>]+", url) and (ip := public_ip(url))):
        log(f"voice worker named an MP3 URL that is not a public https link: {str(url)[:200]!r}")
        return False
    body = fetch(url, max_bytes=VOICE["max_mp3_bytes"], pin=ip, binary=True)
    if not body:
        log(f"could not fetch the MP3 (or it is over {VOICE['max_mp3_bytes']} bytes): {url}")
        return False
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(body)
    return True


def why_not_vidiq(db, est):
    """Why vidIQ must not be called for a voiceover estimated at est credits, or None; (reason, balance)."""
    if VOICE["provider"] == "kokoro":
        return "Kokoro is the chosen voice (voice.provider in config/scoring.json)", None
    used = (db.execute("SELECT n FROM api_calls WHERE day = ? AND api = 'vidiq_credits'", (TODAY,)).fetchone() or {"n": 0})["n"]
    if used + est > VIDIQ["credits_per_day"]:
        return f"vidIQ daily cap reached ({used} of {VIDIQ['credits_per_day']} credits, this voiceover estimated at {est})", None
    balance = vidiq_balance()
    if balance is None:
        return "vidIQ balance unknown", None
    if balance - est < VIDIQ["credit_floor"]:
        return f"vidIQ balance {balance} would fall below the credit floor {VIDIQ['credit_floor']} (estimated at {est})", None
    return None, balance


def voice_one(db, slug, narration):
    est = math.ceil(len(narration) / 1000) * VOICE["credits_per_1000_chars"]
    folder = MEDIA / slug
    if bad := sorted(set(UNSAYABLE.findall(narration))):
        fallback, balance = f"narration has characters vidIQ can't take ({' '.join(map(repr, bad))})", None
    else:
        fallback, balance = why_not_vidiq(db, est)
    spent = 0
    if fallback is None:
        db.execute("INSERT INTO api_calls (day, api, n) VALUES (?, 'vidiq_credits', ?) ON CONFLICT DO UPDATE SET n = n + excluded.n",
                   (TODAY, est))
        ok = vidiq_mp3(narration, folder / "narration.mp3")
        after = vidiq_balance()
        if after is not None:  # unreadable: the reservation stands
            spent = max(0, balance - after)
            db.execute("UPDATE api_calls SET n = n + ? WHERE day = ? AND api = 'vidiq_credits'", (spent - est, TODAY))
        else:
            spent = est
        if ok:
            return "vidiq", VOICE["vidiq_voice"], folder / "narration.mp3", spent, None
        fallback = "vidIQ voiceover failed"
    if not kokoro(narration, folder / "narration.wav"):
        return None
    return "kokoro", VOICE["kokoro_voice"], folder / "narration.wav", spent, fallback  # spent: charged by a vidIQ call that failed


def approved(db, slug=None):
    q = """SELECT v.slug, v.folder, v.state, s.script FROM videos v JOIN scripts s USING (slug)
           WHERE v.state = 'gate1_approved' AND s.script IS NOT NULL"""
    return db.execute(q + (" AND v.slug = ?" if slug else " AND v.slug NOT IN (SELECT slug FROM voiceovers)"),
                      (slug,) if slug else ()).fetchall()


def note_provider(row, provider):
    """voice_provider: <provider> in the Video's Script file frontmatter (reconcile leaves keys it doesn't own alone)."""
    path = QUEUE / (row["folder"] or folder_for(row["state"])) / f"{row['slug']}.md"
    if not path.is_file():
        return
    text = path.read_text()
    m = re.match(r"---\n(.*?)\n---\n", text, re.S)
    lines = [l for l in (m.group(1).split("\n") if m else []) if not l.startswith("voice_provider:")]
    path.write_text("---\n" + "\n".join(lines + [f"voice_provider: {provider}"]) + "\n---\n" + (text[m.end():] if m else text))


def main():
    db = connect()
    if sys.argv[1:2] == ["--draft"]:
        rows = approved(db, sys.argv[2]) if len(sys.argv) == 3 else []
        if not rows:
            sys.exit("voice: --draft <slug> needs a Gate 1-approved Video with a Script")
        ok = kokoro(voice_text(json.loads(rows[0]["script"])), MEDIA / rows[0]["slug"] / "draft.wav")
        sys.exit(0 if ok else "voice: Kokoro draft failed")
    for row in approved(db):
        slug = os.environ["SV_SLUG"] = row["slug"]  # sv-claude logs it with each model call
        try:
            made = voice_one(db, slug, voice_text(json.loads(row["script"])))
        except Exception as e:  # one bad Script must not stop the others
            log(f"{slug}: {e!r}")
            made = None
        if made is None:
            db.execute("INSERT OR IGNORE INTO attention (slug, message) VALUES (?, ?)",
                       (f"VOICE-{slug}", FAILED + "neither vidIQ nor Kokoro made it; tried again next run"))
            continue
        provider, voice, path, credits, fallback = made
        db.execute("INSERT INTO voiceovers (slug, provider, voice, file, credits, fallback) VALUES (?, ?, ?, ?, ?, ?)",
                   (slug, provider, voice, str(path), credits, fallback))
        db.execute("UPDATE attention SET resolved_at = datetime('now') WHERE slug = ? AND resolved_at IS NULL", (f"VOICE-{slug}",))
        note_provider(row, provider)
        log(f"{slug}: {provider} voiceover" + (f" ({fallback})" if fallback else ""))


if __name__ == "__main__":
    main()
