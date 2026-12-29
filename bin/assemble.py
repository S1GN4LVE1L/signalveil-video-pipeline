#!/usr/bin/env python3
"""Assembly: each `checked` Short -> $SV_MEDIA_DIR/<slug>/final.mp4 -> Gate 2 (plan Phase 6, issue #10; plans/issue-10-assembly.md).
1. ffmpeg normalises the Voiceover (48 kHz) and each animated Higgsfield Shot (theme size, constant frame rate, silent, its
   length) into work/public/, with the fonts: Remotion's public dir for this Video.
2. Remotion's `Short` composition renders work/props.json: the intro bumper, then the Voiceover with its Shots (scaled to
   its length; thumbnail plates left out) and captions (the Script's words on Whisper's timings from words.json). If
   Remotion fails, ffmpeg alone renders it: theme-colour cards and the animations joined, the captions and card text burned
   in from captions.ass, the Voiceover muxed.
3. Two-pass loudnorm to `assembly.lufs`. 4. Checks on final.mp4: size, length, codecs, loudness (ebur128), and captions
   equal to the Script (read back from what the renderer was given). All pass: gate2_pending. Any fails: Held (why in
   videos.hold); moved to approved/ it goes to Gate 2 as it is. A render of the wrong size or codecs is broken, not Held;
   like no render at all, it stays `checked` with Attention (ASSEMBLY-<slug>), tried again next run. The check results go in the Video's file. No model call.
Env: see lib/svdb.py, SV_SCORING, SV_FFMPEG (absolute path to an ffmpeg with libass; ffprobe beside it), SV_NPX.
"""
import difflib, json, os, pathlib, re, shutil, subprocess, sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lib"))
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from svdb import MEDIA, QUEUE, REPO, clean, connect
from reconcile import folder_for
from check import norm
from shotlist import ANIMATED
from script_text import spoken_text

CFG = json.loads(pathlib.Path(os.environ.get("SV_SCORING") or REPO / "config/scoring.json").read_text())["assembly"]
THEME = json.loads((REPO / "video/theme.json").read_text())
FPS, W, H = THEME["fps"], THEME["width"], THEME["height"]
FFMPEG = os.environ.get("SV_FFMPEG") or "/usr/bin/ffmpeg"
FFPROBE = str(pathlib.Path(FFMPEG).with_name("ffprobe"))
NPX = os.environ.get("SV_NPX") or "npx"
TIMEOUT = int(os.environ.get("SV_RENDER_TIMEOUT") or 1800)  # seconds per render
HELD = "Short Held before Gate 2: "
PAGE = 3  # caption words shown at once
LOCAL = {"title_card": "TitleCard", "code": "Code", "terminal": "Terminal", "diagram": "Diagram"}  # slots are the props


def log(msg):
    print(f"assemble: {msg}", file=sys.stderr)


def attention(db, slug, message):
    """One open item per Video, kept current, never a new one each run (reconcile runs every 15 minutes)."""
    if not db.execute("UPDATE attention SET message = ? WHERE slug = ? AND resolved_at IS NULL", (message, f"ASSEMBLY-{slug}")).rowcount:
        db.execute("INSERT INTO attention (slug, message) VALUES (?, ?)", (f"ASSEMBLY-{slug}", message))


def run(cmd, cwd=None):
    try:
        return subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, timeout=TIMEOUT)
    except (OSError, subprocess.TimeoutExpired) as e:
        return subprocess.CompletedProcess(cmd, -1, "", str(e))


def why(r):
    return f"{pathlib.Path(r.args[0]).name} exited {r.returncode}: {' '.join(r.stderr.split())[-200:]}"


def ffmpeg(*args, cwd=None):
    return run([FFMPEG, "-hide_banner", "-nostdin", "-y", *map(str, args)], cwd)


def probe(path):
    r = run([FFPROBE, "-v", "error", "-show_entries", "stream=codec_type,codec_name,width,height:format=duration", "-of", "json", str(path)])
    if r.returncode:
        raise RuntimeError(why(r))
    return json.loads(r.stdout)


def timeline(db, slug, script, total):
    """The Shots in the runtime as Short segments {component, from, frames, props}, each Shot's duration_s scaled by one
    factor so they fill the Voiceover's total frames; and the animations to normalise {public name: Shot file}."""
    rows = {r["n"]: r for r in db.execute("SELECT n, renderer, clip_file, fallback FROM shots WHERE slug = ?", (slug,))}
    shots = [(n, s) for n, s in enumerate(script["shots"], 1) if s["type"] != "thumbnail_plate"]
    runtime = sum(s["duration_s"] for _, s in shots)
    claims = {c["claim"]: c for c in script["claims"]}
    outline = script.get("outline") or [script["hook"]]  # Scripts before #22 have no Outline
    segs, clips, done = [], {}, 0
    for n, s in shots:
        start = round(done / runtime * total)
        done += s["duration_s"]
        end = round(done / runtime * total)
        r, slots = rows.get(n), s["slots"]
        if s["type"] in ANIMATED:
            if r and r["clip_file"]:  # animated (a Shot that fell back has none)
                clips[f"shot-{n}.mp4"] = r["clip_file"]
                comp, props = "Clip", {"src": f"shot-{n}.mp4"}
            else:  # fell back: a card with the Outline point being narrated as it starts
                comp, props = "TitleCard", {"title": outline[start * len(outline) // total]}
        elif s["type"] in ("stat_card", "source_tag"):  # the Claim's words and its Source tag, both set by code
            c = claims[slots["claim"]]
            comp = "StatCard" if s["type"] == "stat_card" else "SourceTag"
            props = {"text": c["text"], "source_tag": c.get("source_tag", "")} if comp == "StatCard" else {"source_tag": c.get("source_tag", "")}
        else:
            comp, props = LOCAL[s["type"]], dict(slots)
        if end > start:
            segs.append({"component": comp, "from": start, "frames": end - start, "props": props})
    return segs, clips


def captions(narration, words, total):
    """Caption pages: the Script's words, its spelling, on the heard timings. Script tokens matching heard ones take their
    times; a run heard differently shares the heard run's span; words not heard are spread between their neighbours.
    Pages of up to PAGE words, a sentence end closing one. Frames count from the Voiceover's start."""
    shown = []
    for piece in narration.split():  # a piece with no letter or digit (e.g. "—") joins the word before
        if norm(piece) or not shown:
            shown.append(piece)
        else:
            shown[-1] += " " + piece
    said = [(i, tok) for i, w in enumerate(shown) for tok in norm(w)]
    heard = [(j, tok) for j, w in enumerate(words) for tok in norm(w["word"])]
    times = [None] * len(shown)

    def put(i, s, e):
        times[i] = (min(s, times[i][0]), max(e, times[i][1])) if times[i] else (s, e)

    for op, i1, i2, j1, j2 in difflib.SequenceMatcher(None, [t for _, t in said], [t for _, t in heard], autojunk=False).get_opcodes():
        if op == "equal":
            for k in range(i2 - i1):
                w = words[heard[j1 + k][0]]
                put(said[i1 + k][0], w["start"], w["end"])
        elif op == "replace":
            s, e = words[heard[j1][0]]["start"], words[heard[j2 - 1][0]]["end"]
            for k in range(i2 - i1):
                put(said[i1 + k][0], s + (e - s) * k / (i2 - i1), s + (e - s) * (k + 1) / (i2 - i1))
    secs = total / FPS
    i = 0
    while i < len(shown):  # spread each run of unheard words between the words around it
        if times[i]:
            i += 1
            continue
        j = i
        while j < len(shown) and not times[j]:
            j += 1
        s = times[i - 1][1] if i else 0
        e = times[j][0] if j < len(shown) else secs
        for k in range(i, j):
            times[k] = (s + (e - s) * (k - i) / (j - i), s + (e - s) * (k - i + 1) / (j - i))
        i = j
    pages, page = [], []
    for text, (s, e) in zip(shown, times):
        f = round(s * FPS)
        page.append({"text": text, "from": f, "frames": max(1, round(e * FPS) - f)})
        if len(page) == PAGE or re.search(r"[.!?][\"')\]]*$", text):
            pages.append(page)
            page = []
    pages += [page] if page else []
    return [{"from": p[0]["from"], "frames": max(1, p[-1]["from"] + p[-1]["frames"] - p[0]["from"]), "words": p} for p in pages]


def ass_text(s):
    """Text libass shows as written: \\ (with a word joiner after it, so \\N stays text), { and } escaped."""
    return s.replace("\\", "\\\u2060").replace("{", "\\{").replace("}", "\\}").replace("\n", "\\N")


def ass_colour(hex_rgb):
    return "&H00" + hex_rgb[5:7] + hex_rgb[3:5] + hex_rgb[1:3]


def ass_time(frame):
    cs = round(frame * 100 / FPS)
    return f"{cs // 360000}:{cs // 6000 % 60:02}:{cs // 100 % 60:02}.{cs % 100:02}"


def card_text(seg):
    p = seg["props"]
    return {"TitleCard": lambda: p["title"], "Code": lambda: p["code"], "Terminal": lambda: "\n".join("$ " + l for l in p["lines"]),
            "Diagram": lambda: "\n↓\n".join(p["nodes"]), "StatCard": lambda: f"{p['text']}\n\nSource: {p['source_tag']}",
            "SourceTag": lambda: f"Source {p['source_tag']}"}[seg["component"]]()


def write_ass(path, bumper, segs, pages):
    """The ffmpeg render's text: the bumper, each local card's content and the captions (style Caption)."""
    text = ass_colour(THEME["text"])
    style = lambda name, font, size, align, margin_v: (f"Style: {name},{font},{size},{text},{text},&H00000000,&H80000000,1,0,0,0,"
                                                       f"100,100,0,0,1,{4 if name == 'Caption' else 0},0,{align},90,90,{margin_v},1")
    out = ["[Script Info]", "ScriptType: v4.00+", f"PlayResX: {W}", f"PlayResY: {H}", "WrapStyle: 0", "", "[V4+ Styles]",
           "Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, "
           "StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding",
           style("Bumper", THEME["font"], 150, 5, 0), style("Card", THEME["font"], 96, 5, 0), style("Mono", THEME["mono"], 56, 4, 0),
           style("Caption", THEME["font"], 104, 2, 400), "", "[Events]",
           "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text",
           f"Dialogue: 0,{ass_time(0)},{ass_time(bumper)},Bumper,,0,0,0,,{ass_text(THEME['bumper_text'])}"]
    for s in segs:
        if s["component"] != "Clip":
            out.append(f"Dialogue: 0,{ass_time(bumper + s['from'])},{ass_time(bumper + s['from'] + s['frames'])},"
                       f"{'Mono' if s['component'] in ('Code', 'Terminal') else 'Card'},,0,0,0,,{ass_text(card_text(s))}")
    for p in pages:
        out.append(f"Dialogue: 1,{ass_time(bumper + p['from'])},{ass_time(bumper + p['from'] + p['frames'])},Caption,,0,0,0,,"
                   + ass_text(" ".join(w["text"] for w in p["words"])))
    path.write_text("\n".join(out) + "\n")


def ass_captions(path):
    """The caption text in captions.ass as libass shows it: override blocks hidden, \\N \\n \\h as spaces, escapes undone."""
    lines = [l.split(",", 9)[9] for l in path.read_text().split("\n") if l.startswith("Dialogue: ") and l.split(",")[3] == "Caption"]
    shown = [re.sub(r"\\[Nnh]", " ", re.sub(r"(?<!\\)\{[^}]*\}", "", l)) for l in lines]
    return " ".join(l.replace("\\{", "{").replace("\\}", "}").replace("\\\u2060", "\\") for l in shown)


def remotion(work):
    """(render, None) or (None, why it failed)."""
    out = work / "render.mp4"
    r = run([NPX, "remotion", "render", "src/index.ts", "Short", str(out), f"--props={work / 'props.json'}",
             f"--public-dir={work / 'public'}", "--log=error"], cwd=REPO / "video")
    return (out, None) if not r.returncode and out.is_file() else (None, why(r))


def ffmpeg_render(work, bumper, segs, total):
    """Cards in the theme colour (bumper, local Shots) and the normalised animations, joined; captions.ass burned in; the
    Voiceover after the bumper. Script text is only in captions.ass, never in the filter string. (render, None) or (None, why)."""
    bg = THEME["background"].lstrip("#")
    card = lambda frames: ["-f", "lavfi", "-i", f"color=c=0x{bg}:s={W}x{H}:r={FPS}:d={frames / FPS}"]
    inputs = card(bumper)
    for s in segs:
        inputs += ["-i", f"public/{s['props']['src']}"] if s["component"] == "Clip" else card(s["frames"])
    n = 1 + len(segs)
    graph = (f"{''.join(f'[{i}:v]' for i in range(n))}concat=n={n}:v=1:a=0,format=yuv420p,ass=captions.ass:fontsdir=public/fonts[v];"
             f"[{n}:a]adelay={round(bumper * 1000 / FPS)}:all=1,apad[a]")
    r = ffmpeg(*inputs, "-i", "public/narration.wav", "-filter_complex", graph, "-map", "[v]", "-map", "[a]", "-t", total / FPS,
               "-r", FPS, "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-ar", 48000, "render.mp4", cwd=work)
    return (work / "render.mp4", None) if not r.returncode else (None, why(r))


def loudnorm(render, final):
    """Two-pass loudnorm to the configured loudness; the video stream is copied. Writes final atomically."""
    target = f"I={CFG['lufs']}:TP={CFG['true_peak']}:LRA=11"
    r = ffmpeg("-i", render, "-vn", "-af", f"loudnorm={target}:print_format=json", "-f", "null", "-")
    try:
        m = json.loads(re.findall(r"\{[^{}]*\}", r.stderr)[-1])
        if not all(-1e3 < float(m[k]) < 1e3 for k in ("input_i", "input_tp", "input_lra", "input_thresh", "target_offset")):
            raise ValueError(m)
    except (IndexError, KeyError, ValueError) as e:
        raise RuntimeError(f"loudness not measurable: {why(r) if r.returncode else repr(e)[:200]}")
    tmp = final.with_name("final.tmp.mp4")
    r = ffmpeg("-i", render, "-c:v", "copy", "-af",
               f"loudnorm={target}:measured_I={m['input_i']}:measured_TP={m['input_tp']}:measured_LRA={m['input_lra']}:"
               f"measured_thresh={m['input_thresh']}:offset={m['target_offset']}:linear=true",
               "-c:a", "aac", "-b:a", "192k", "-ar", 48000, "-shortest", "-movflags", "+faststart", tmp)
    if r.returncode:
        raise RuntimeError(why(r))
    tmp.replace(final)


def lufs(path):
    r = ffmpeg("-nostats", "-i", path, "-filter_complex", "ebur128", "-f", "null", "-")
    found = re.findall(r"^\s+I:\s+(\S+) LUFS", r.stderr, re.M)
    return float(found[-1]) if found and not r.returncode else None


def checks(final, captions_ok):
    """[(name, ok)] for size, length, codecs, loudness, captions: each named as measured, so the Founder sees the value."""
    p = probe(final)
    v = next((s for s in p["streams"] if s["codec_type"] == "video"), {})
    a = next((s for s in p["streams"] if s["codec_type"] == "audio"), {})
    d, l = float(p["format"]["duration"]), lufs(final)
    size = (v.get("width"), v.get("height")) == (W, H)
    length = CFG["min_s"] <= d <= CFG["max_s"]
    codecs = (v.get("codec_name"), a.get("codec_name")) == ("h264", "aac")
    loud = l is not None and abs(l - CFG["lufs"]) <= CFG["lufs_tolerance"]
    window = f"{CFG['min_s']:g}–{CFG['max_s']:g} s"
    return [(f"{v.get('width')}×{v.get('height')}" + ("" if size else f", not {W}×{H}"), size),
            (f"{d:.1f} s, {'within' if length else 'outside'} {window}", length),
            ("H.264/AAC" if codecs else f"codecs {v.get('codec_name')}/{a.get('codec_name')}, not H.264/AAC", codecs),
            (f"{'unmeasured' if l is None else f'{l:.1f}'} LUFS, {'within' if loud else 'not within'} ±{CFG['lufs_tolerance']:g} of {CFG['lufs']:g}", loud),
            ("Captions match the Script" if captions_ok else "Captions differ from the Script", captions_ok)]


def note(row, renderer, fallback, final, results):
    """The `## Assembly` section of the Video's file: the render, how it was made and each check's result."""
    path = QUEUE / (row["folder"] or folder_for(row["state"])) / f"{row['slug']}.md"
    if not path.is_file():
        return
    text = path.read_text().split("\n## Assembly\n")[0].rstrip("\n")
    lines = ["", "", "## Assembly", "Rendered by Remotion" if renderer == "remotion" else f"Rendered by ffmpeg ({clean(fallback)})",
             f"[final.mp4]({final.as_uri()})", ""] + [f"- {name}: {'ok' if ok else 'failed'}" for name, ok in results]
    path.write_text(text + "\n".join(lines) + "\n")


def assemble(db, row):
    slug, script = row["slug"], json.loads(row["script"])
    folder = MEDIA / slug
    work, final = folder / "work", folder / "final.mp4"
    shutil.rmtree(work, ignore_errors=True)
    pub = work / "public"
    shutil.copytree(REPO / "video/public/fonts", pub / "fonts")
    if (r := ffmpeg("-i", row["voice"], "-ar", 48000, "-ac", 2, pub / "narration.wav")).returncode:
        raise RuntimeError(f"Voiceover not normalised: {why(r)}")
    total = round(float(probe(pub / "narration.wav")["format"]["duration"]) * FPS)
    bumper = round(THEME["bumper_s"] * FPS)
    segs, clips = timeline(db, slug, script, total)
    for s in segs:
        if s["component"] == "Clip":
            n = s["frames"]
            r = ffmpeg("-i", clips[s["props"]["src"]], "-an", "-vf",
                       f"scale={W}:{H}:force_original_aspect_ratio=increase,crop={W}:{H},setsar=1,fps={FPS},"
                       f"tpad=stop_mode=clone:stop_duration={n / FPS}", "-frames:v", n, "-r", FPS,
                       "-c:v", "libx264", "-preset", "veryfast", "-pix_fmt", "yuv420p", pub / s["props"]["src"])
            if r.returncode:
                raise RuntimeError(f"Shot {s['props']['src']} not normalised: {why(r)}")
    spoken = spoken_text(script)
    pages = captions(spoken, json.loads(pathlib.Path(row["words"]).read_text()), total)
    props = {"duration_s": (bumper + total) / FPS, "bumper_frames": bumper, "narration": "narration.wav", "shots": segs, "captions": pages}
    (work / "props.json").write_text(json.dumps(props, ensure_ascii=False))
    render, failed = remotion(work)
    renderer, fallback = "remotion", None
    if render:
        given = " ".join(w["text"] for p in json.loads((work / "props.json").read_text())["captions"] for w in p["words"])
    else:
        renderer, fallback = "ffmpeg", f"Remotion failed: {failed}"
        write_ass(work / "captions.ass", bumper, segs, pages)
        render, failed2 = ffmpeg_render(work, bumper, segs, bumper + total)
        if not render:
            attention(db, slug, f"neither Remotion nor ffmpeg rendered it ({clean(failed)[:150]}; {clean(failed2)[:150]}); "
                                "it stays before Gate 2 and is tried again next run")
            return
        given = ass_captions(work / "captions.ass")
    loudnorm(render, final)
    results = checks(final, given == " ".join(spoken.split()))
    if broken := [name for name, ok in results[:3:2] if not ok]:  # size or codecs: a broken render, never the Founder's call
        final.unlink()
        attention(db, slug, f"the render is broken ({'; '.join(broken)}); it stays before Gate 2 and is tried again next run")
        return
    failed_checks = [name for name, ok in results if not ok]
    hold = (HELD + "; ".join(failed_checks) + ". Move it to approved/ to take it to Gate 2 as it is, or to rejected/ to "
            "reject it.") if failed_checks else None
    db.execute("INSERT OR REPLACE INTO assemblies (slug, renderer, file, fallback, checks) VALUES (?, ?, ?, ?, ?)",
               (slug, renderer, str(final), fallback, json.dumps(results)))
    db.execute("UPDATE videos SET state = ?, hold = ?, updated_at = datetime('now') WHERE slug = ? AND state = 'checked'",
               ("flagged" if hold else "gate2_pending", hold, slug))
    db.execute("UPDATE attention SET resolved_at = datetime('now') WHERE slug = ? AND resolved_at IS NULL", (f"ASSEMBLY-{slug}",))
    note(row, renderer, fallback, final, results)
    log(f"{slug}: {renderer}, " + ("Held" if hold else "at Gate 2"))


def main():
    db = connect()
    db.execute("""UPDATE attention SET resolved_at = datetime('now') WHERE slug GLOB 'ASSEMBLY-*' AND resolved_at IS NULL
                  AND substr(slug, 10) NOT IN (SELECT slug FROM videos WHERE state = 'checked')""")
    # LEFT JOINs: a checked Video missing its Voiceover or word list is shown in Attention, not passed over in silence
    for row in db.execute("""SELECT v.slug, v.state, v.folder, s.script, o.file AS voice, c.words FROM videos v
                             LEFT JOIN scripts s USING (slug) LEFT JOIN voiceovers o USING (slug) LEFT JOIN checks c USING (slug)
                             WHERE v.state = 'checked' AND v.kind = 'short' ORDER BY v.slug""").fetchall():
        try:
            assemble(db, row)
        except Exception as e:  # one bad Video must not stop the others; it stays before Gate 2
            log(f"{row['slug']}: {e!r}")
            attention(db, row["slug"], f"assembly failed: {clean(repr(e))[:200]}; tried again next run")


if __name__ == "__main__":
    main()
