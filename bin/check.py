#!/usr/bin/env python3
"""Caption checks: each `producing` Video's Voiceover against its Script (plan Phase 6, issue #9; plans/issue-9-caption-checks.md).
The Voiceover is transcribed into one word list [{word, start, end, p}] at $SV_MEDIA_DIR/<slug>/words.json, with the
Script's terms as vocabulary: by whisper.cpp (`whisper-cli -ojf -ml 1 -sow`), or by faster-whisper when whisper.cpp is
missing, fails or gives an unusable list. Then: the heard words against the Script's narration, words heard below
checks.min_p, and the Script's people (spelling). Nothing found: `checked`. Anything found: Held (`flagged`, why in
videos.hold), which the Founder accepts (approved/: `checked`) or rejects. No transcriber: the Video stays `producing`,
never reaching Gate 2, with Attention (CHECKS-<slug>), and the next run tries again. No model call.
Env: see lib/svdb.py, SV_SCORING, SV_WHISPER (whisper-cli), SV_WHISPER_MODEL, SV_FASTER_WHISPER (its venv's python), SV_FW_MODEL.
"""
import difflib, json, os, pathlib, re, shutil, subprocess, sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lib"))
from svdb import MEDIA, REPO, clean, connect
from script_text import spoken_text

CFG = json.loads(pathlib.Path(os.environ.get("SV_SCORING") or REPO / "config/scoring.json").read_text())["checks"]
HOME = pathlib.Path.home() / ".local/share/signalveil"
WHISPER = os.environ.get("SV_WHISPER") or str(HOME / "whisper/build/bin/whisper-cli")
WHISPER_MODEL = pathlib.Path(os.environ.get("SV_WHISPER_MODEL") or HOME / "whisper/ggml-large-v3-turbo-q5_0.bin")
FW = os.environ.get("SV_FASTER_WHISPER") or str(HOME / "faster-whisper/bin/python")
FW_MODEL = os.environ.get("SV_FW_MODEL") or "large-v3-turbo"
TIMEOUT = int(os.environ.get("SV_WHISPER_TIMEOUT") or 1800)  # seconds; CPU-only large-v3-turbo on a Short takes minutes
HELD = "Voiceover Held before Gate 2: "
SHOWN = 10  # findings named per kind in the hold; all of them are in the checks table


def log(msg):
    print(f"check: {msg}", file=sys.stderr)


def attention(db, slug, message):
    """One open item per Video, kept current, never a new one each run (reconcile runs every 15 minutes)."""
    if not db.execute("UPDATE attention SET message = ? WHERE slug = ? AND resolved_at IS NULL", (message, f"CHECKS-{slug}")).rowcount:
        db.execute("INSERT INTO attention (slug, message) VALUES (?, ?)", (f"CHECKS-{slug}", message))


def prompt(terms):
    """The terms, whole, in at most 223 UTF-8 bytes: whisper.cpp keeps 223 prompt tokens, each at least one byte,
    and silently drops the start of a longer prompt."""
    out = ""
    for term in terms:
        nxt = f"{out}, {term}" if out else term
        if len(nxt.encode()) > 223:
            break
        out = nxt
    return out


def usable(words):
    """words if a non-empty list of {word, start, end, p} with a word and numbers, else None (fail closed)."""
    num = lambda x: isinstance(x, (int, float)) and not isinstance(x, bool)
    ok = isinstance(words, list) and words and all(
        isinstance(w, dict) and isinstance(w.get("word"), str) and w["word"] and num(w.get("start")) and num(w.get("end"))
        and num(w.get("p")) and 0 <= w["p"] <= 1 for w in words)
    return words if ok else None


def run(cmd):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=TIMEOUT)
    except (OSError, subprocess.TimeoutExpired) as e:
        log(f"{cmd[0]} failed to run: {e}")
        return None
    if r.returncode:
        log(f"{cmd[0]} exited {r.returncode}: {' '.join(r.stderr.split())[-300:]}")
        return None
    return r


def whisper_cpp(audio, terms, folder):
    """Word list by whisper.cpp; None when it is missing or fails. With -ml 1 -sow each segment is one word; its p is
    the lowest of its text tokens (special tokens, id >= eot, carry no word)."""
    exe = shutil.which(WHISPER)
    if not (exe and WHISPER_MODEL.is_file()):
        return None
    out = folder / "whisper"
    if not run([exe, "-m", str(WHISPER_MODEL), "-f", str(audio), "-l", "en", "-ojf", "-ml", "1", "-sow",
                "--carry-initial-prompt", "-nf", "-np", "--prompt", prompt(terms), "-of", str(out)]):
        return None
    raw = out.with_suffix(".json")
    try:
        got = json.loads(raw.read_text())
        eot = 50257 if got["model"]["multilingual"] else 50256
        words = []
        for seg in got["transcription"]:
            ps = [tok["p"] for tok in seg["tokens"] if tok["id"] < eot]
            if seg["text"].strip():
                words.append({"word": seg["text"].strip(), "start": seg["offsets"]["from"] / 1000,
                              "end": seg["offsets"]["to"] / 1000, "p": min(ps) if ps else None})
        return usable(words)
    except (OSError, ValueError, KeyError, TypeError) as e:
        log(f"whisper.cpp output unusable: {e!r}")
        return None
    finally:
        raw.unlink(missing_ok=True)


def faster_whisper(audio, terms):
    """Word list by faster-whisper in its own venv (lib/fw_words.py); None when it is missing or fails."""
    if not shutil.which(FW):
        return None
    r = run([FW, str(REPO / "lib/fw_words.py"), str(audio), FW_MODEL, prompt(terms)])
    try:
        return usable(json.loads(r.stdout)) if r else None
    except ValueError:
        log(f"faster-whisper output unusable: {r.stdout[:200]!r}")
        return None


def norm(text):
    return re.findall(r"[a-z0-9]+(?:['.][a-z0-9]+)*", text.lower())


SMALL = {w: i for i, w in enumerate("zero one two three four five six seven eight nine ten eleven twelve thirteen "
                                    "fourteen fifteen sixteen seventeen eighteen nineteen".split())}
SMALL |= {w: 10 * i for i, w in enumerate("twenty thirty forty fifty sixty seventy eighty ninety".split(), 2)}
SCALE = {"hundred": 100, "thousand": 1000, "million": 10 ** 6}


def digits(tokens):
    """Spoken numbers as digits ("two point one" -> "2.1", "twenty four" -> "24"), so a Voiceover heard either way
    matches its Script. shortcut: cardinals and decimals only (no ordinals, "a hundred", or "two oh"); widen when a
    real Voiceover is Held over one."""
    out, i = [], 0
    while i < len(tokens):
        if tokens[i] not in SMALL:
            out.append(tokens[i])
            i += 1
            continue
        total = cur = 0
        start = i
        while i < len(tokens):
            t = tokens[i]
            if t in SMALL and (i == start or cur % 100 == 0 and (cur or total)
                               or cur % 10 == 0 and cur % 100 >= 20 and SMALL[t] < 10):
                cur += SMALL[t]
            elif t == "and" and cur and cur % 100 == 0 and i + 1 < len(tokens) and tokens[i + 1] in SMALL:
                pass  # "one hundred and five"
            elif t in SCALE and (cur or total):
                total, cur = (total, cur * 100) if t == "hundred" else (total + cur * SCALE[t], 0)
            else:
                break
            i += 1
        num = str(total + cur)
        if i + 1 < len(tokens) and tokens[i] == "point" and SMALL.get(tokens[i + 1], 10) < 10:
            i += 1
            num += "."
            while i < len(tokens) and SMALL.get(tokens[i], 10) < 10:
                num += str(SMALL[tokens[i]])
                i += 1
        out.append(num)
    return out


def differences(narration, words):
    unsep = lambda text: re.sub(r"(?<=\d) (?=\.\d)", "", re.sub(r"(?<=\d),(?=\d{3}\b)", "", text))  # 1,000 -> 1000; "2 .1" -> 2.1
    said, heard = (digits(norm(unsep(t))) for t in (narration, " ".join(w["word"] for w in words)))
    out = []
    for op, i1, i2, j1, j2 in difflib.SequenceMatcher(None, said, heard, autojunk=False).get_opcodes():
        a, b = " ".join(said[i1:i2]), " ".join(heard[j1:j2])
        if op == "replace":
            out.append(f"'{a}' heard as '{b}'")
        elif op == "delete":
            out.append(f"'{a}' not heard")
        elif op == "insert":
            out.append(f"'{b}' heard, not in the Script")
    return out


def listed(items):
    return clean("; ".join(items[:SHOWN]) + (f"; and {len(items) - SHOWN} more" if len(items) > SHOWN else ""))


def check(db, row):
    slug, script = row["slug"], json.loads(row["script"])
    terms, folder = script.get("terms", []), MEDIA / row["slug"]
    folder.mkdir(parents=True, exist_ok=True)
    transcriber, words = "whisper.cpp", whisper_cpp(row["file"], terms, folder)
    if words is None:
        transcriber, words = "faster-whisper", faster_whisper(row["file"], terms)
    if words is None:
        attention(db, slug, "no transcriber made a word list of the Voiceover (whisper.cpp, faster-whisper); "
                            "it stays before Gate 2 and is tried again next run")
        return
    if not isinstance(script.get("narration"), str) or not script["narration"].strip():
        raise ValueError("Script has no narration")
    (folder / "words.json").write_text(json.dumps(words))
    diff = differences(spoken_text(script), words)
    low = [f"{w['word']} ({w['p']:.2g})" for w in words if w["p"] < CFG["min_p"]]
    people = script.get("people", [])
    db.execute("INSERT INTO checks (slug, transcriber, words, differences, low_p, people) VALUES (?, ?, ?, ?, ?, ?)",
               (slug, transcriber, str(folder / "words.json"), json.dumps(diff), json.dumps(low), json.dumps(people)))
    found = ([f"It differs from the Script: {listed(diff)}"] if diff else []) + \
            ([f"Low-confidence words: {listed(low)}"] if low else []) + \
            ([f"Names to confirm the spelling of: {listed(people)}"] if people else [])
    hold = HELD + ". ".join(found) + (". Move it to approved/ to confirm these words and names as heard, or to rejected/ "
                                     "to reject it (the way to make it again).") if found else None
    db.execute("UPDATE videos SET state = ?, hold = ?, updated_at = datetime('now') WHERE slug = ? AND state = 'producing'",
               ("flagged" if hold else "checked", hold, slug))
    db.execute("UPDATE attention SET resolved_at = datetime('now') WHERE slug = ? AND resolved_at IS NULL", (f"CHECKS-{slug}",))
    log(f"{slug}: {transcriber}, " + ("Held" if hold else "checked"))


def main():
    db = connect()
    db.execute("""UPDATE attention SET resolved_at = datetime('now') WHERE slug GLOB 'CHECKS-*' AND resolved_at IS NULL
                  AND substr(slug, 8) NOT IN (SELECT slug FROM videos WHERE state = 'producing')""")
    for row in db.execute("""SELECT v.slug, s.script, o.file FROM videos v JOIN scripts s USING (slug) JOIN voiceovers o USING (slug)
                             WHERE v.state = 'producing'""").fetchall():
        try:
            check(db, row)
        except Exception as e:  # one bad Video must not stop the others; it stays before Gate 2
            log(f"{row['slug']}: {e!r}")
            attention(db, row["slug"], f"caption checks failed: {clean(repr(e))[:200]}; tried again next run")


if __name__ == "__main__":
    main()
