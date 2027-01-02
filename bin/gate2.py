#!/usr/bin/env python3
"""Gate 2 Packaging draft (issue #11; plans/issue-11-gate2-distribution.md): each `gate2_pending` Short without one gets
- `title`: from the tool-less `bin/sv-claude title` pass over its approved Script only (hook, Outline, narration), matching
  schemas/title.schema.json and YouTube's title rules, retried once; else the Opportunity's working title;
- `thumbnail`: thumbnail.jpg in its media folder, from the Still of its thumbnail plate Shot, else a frame of final.mp4;
- `publish_at`: empty, so it stays a private draft on YouTube until the Founder sets a time; the section names the next
  slot, the first Mon, Wed or Fri after SV_TODAY, 17:00 local time.
They go into its packaging row and its file's frontmatter, with a `## Gate 2` section saying they can be edited; reconcile
reads the Founder's edits when the file is moved to approved/. Env: see lib/svdb.py, SV_FFMPEG.
"""
import datetime, json, os, pathlib, re, subprocess, sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lib"))
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from svdb import MEDIA, QUEUE, REPO, TODAY, check_keywords, clean, connect, schema_errors
from reconcile import PACKAGING, folder_for, title_errors
from scripts import ask

SCHEMA = json.loads((REPO / "schemas/title.schema.json").read_text())
check_keywords(SCHEMA)
FFMPEG = os.environ.get("SV_FFMPEG") or "/usr/bin/ffmpeg"
SLOT_DAYS, SLOT_TIME = (0, 2, 4), "17:00"  # Mon, Wed, Fri (plan: default publishAt for Shorts)


def log(msg):
    print(f"gate2: {msg}", file=sys.stderr)


def next_slot():
    d = datetime.date.fromisoformat(TODAY) + datetime.timedelta(days=1)
    while d.weekday() not in SLOT_DAYS:
        d += datetime.timedelta(days=1)
    return f"{d} {SLOT_TIME}"


def title(slug, script, record):
    reply = ask("title", SCHEMA, lambda r: schema_errors(SCHEMA, r) or title_errors(r["title"]), script={k: script.get(k) for k in ("hook", "outline", "narration")})
    if reply:
        return reply["title"]
    log(f"{slug}: no usable title; the working title is drafted instead")
    return re.sub(r"[<>]", "", clean(record.get("working_title") or slug))[:100]


def thumbnail(db, slug, script, final):
    """thumbnail.jpg from the thumbnail plate's Still, else a frame of final.mp4 after the bumper; '' if ffmpeg fails."""
    plates = [n for n, s in enumerate(script["shots"], 1) if s["type"] == "thumbnail_plate"]
    still = db.execute(f"SELECT still_file FROM shots WHERE slug = ? AND still_file IS NOT NULL AND n IN ({','.join('?' * len(plates))}) ORDER BY n",
                       (slug, *plates)).fetchone() if plates else None
    src = ["-i", still[0]] if still else ["-ss", "2", "-i", final]
    out = MEDIA / slug / "thumbnail.jpg"
    r = subprocess.run([FFMPEG, "-hide_banner", "-nostdin", "-y", "-v", "error", *src, "-frames:v", "1", "-q:v", "3", str(out)],
                       capture_output=True, text=True)
    if r.returncode:
        log(f"{slug}: no thumbnail made ({' '.join(r.stderr.split())[-200:]}); YouTube will pick a frame")
        return ""
    return out.name


def note(row, pack):
    """Sets the Packaging keys in the Video file's frontmatter (other keys kept) and writes its `## Gate 2` section."""
    path = QUEUE / (row["folder"] or folder_for(row["state"])) / f"{row['slug']}.md"
    if not path.is_file():
        return
    text = path.read_text()
    m = re.match(r"---\n(.*?)\n---\n", text, re.S)
    lines, body = (m.group(1).split("\n"), text[m.end():]) if m else ([], text)
    lines = [l for l in lines if not (k := re.match(r"(\w+):", l)) or k.group(1) not in PACKAGING]
    lines += [f"title: {json.dumps(pack['title'], ensure_ascii=False)}", f"thumbnail: {pack['thumbnail']}", f"publish_at: {pack['publish_at']}"]
    body = body.split("\n## Gate 2\n")[0].rstrip("\n")
    thumb = f"![thumbnail]({(MEDIA / row['slug'] / pack['thumbnail']).as_uri()})" if pack["thumbnail"] else "No thumbnail: YouTube picks a frame."
    body += "\n\n## Gate 2\n" + "\n".join([
        "Packaging, editable in the frontmatter above: `title` (1 to 100 characters, no < or >), `thumbnail` (a JPEG or PNG "
        "of at most 2 MB in this Video's media folder; empty lets YouTube pick a frame) and `publish_at` (local time, "
        f"YYYY-MM-DD HH:MM; the next slot is {next_slot()}).", "", thumb, "",
        "Move this file to approved/ to pass Gate 2: it goes to YouTube as a private Video. With `publish_at` "
        "empty it stays private; with a time, YouTube publishes it then. It is sent as having no paid promotion. Or move it to rejected/ (add a one-word `reason:` line if you like).", ""])
    path.write_text("---\n" + "\n".join(lines) + "\n---\n" + body)


def main():
    db = connect()
    for row in db.execute("""SELECT v.slug, v.state, v.folder, s.script, o.record, a.file FROM videos v JOIN scripts s USING (slug)
                             JOIN assemblies a USING (slug) LEFT JOIN opportunities o USING (opp_id) LEFT JOIN packaging p USING (slug)
                             WHERE v.state = 'gate2_pending' AND v.kind = 'short' AND p.slug IS NULL ORDER BY v.slug""").fetchall():
        slug, script = row["slug"], json.loads(row["script"])
        os.environ["SV_SLUG"] = slug  # sv-claude logs it with each model call
        try:
            pack = {"title": title(slug, script, json.loads(row["record"] or "{}")), "thumbnail": thumbnail(db, slug, script, row["file"]),
                    "publish_at": ""}
        except Exception as e:  # one bad Video must not stop the others; it is drafted next run
            log(f"{slug}: {e!r}")
            continue
        db.execute("INSERT INTO packaging (slug, title, thumbnail, publish_at) VALUES (:slug, :title, :thumbnail, :publish_at)",
                   {"slug": slug, **pack})
        note(row, pack)
        log(f"{slug}: Packaging drafted")


if __name__ == "__main__":
    main()
