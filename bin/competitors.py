#!/usr/bin/env python3
"""Competitor watch (plan Phase 1 step 8): Competitor videos of the Competitors in $SV_CONFIG_DIR/competitors.txt into competitor_videos.
Daily: each channel's free RSS feed (latest ~15 uploads, no quota). On first add and then weekly: the full upload history
through the Data API (channels.list for the uploads playlist, cached; playlistItems.list pages; videos.list for views and
duration, also daily for Competitor videos without a duration, re-asked after backfill_days when unanswered), 1 unit per call, counted as youtube_units in api_calls.
A history cut off (max_pages, odd page token, no answer) opens an Attention item for that Competitor (resolved by the next
complete one). Each run then stores each Competitor's Breakout baseline (median views of its Competitor Shorts).
Titles are third-party text: stored for plain code and tool-less passes only. Run by bin/feed-opportunities.sh before bin/opportunities.py. Env: see lib/svdb.py; SV_CONFIG_DIR, SV_SCORING.
"""
import datetime, json, os, pathlib, re, statistics, sys, urllib.parse
import xml.etree.ElementTree as ET  # never fetches external entities; expat >= 2.4.1 bounds entity expansion

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lib"))
from svdb import REPO, SHORT, TODAY, connect, fetch

CFG = json.loads(pathlib.Path(os.environ.get("SV_SCORING") or REPO / "config/scoring.json").read_text())["competitors"]
CONFIG_DIR = pathlib.Path(os.environ.get("SV_CONFIG_DIR") or pathlib.Path.home() / ".config/signalveil")
API = "https://www.googleapis.com/youtube/v3"
NS = {"a": "http://www.w3.org/2005/Atom", "yt": "http://www.youtube.com/xml/schemas/2015", "media": "http://search.yahoo.com/mrss/"}
VIDEO_ID = re.compile(r"[A-Za-z0-9_-]{11}")


def log(msg):
    print(f"competitors: {msg}", file=sys.stderr)


def store(db, channel, vid, title, published, views):
    if not VIDEO_ID.fullmatch(str(vid)):
        return
    db.execute("""INSERT INTO competitor_videos (video_id, channel_id, title, published_at, views, fetched_at) VALUES (?, ?, ?, ?, ?, ?)
        ON CONFLICT (video_id) DO UPDATE SET title = excluded.title, views = coalesce(excluded.views, views), fetched_at = excluded.fetched_at""",
               (vid, channel, str(title or "")[:300], str(published or "")[:25], views, TODAY))


def rss(db, channel):
    body = fetch(f"https://www.youtube.com/feeds/videos.xml?channel_id={channel}")
    if body is None:
        return log(f"{channel}: RSS feed did not answer")
    try:
        root = ET.fromstring(body)
    except ET.ParseError:
        return log(f"{channel}: RSS feed is not XML")
    for e in root.findall("a:entry", NS):
        stats = e.find("media:group/media:community/media:statistics", NS)
        views = stats.get("views", "") if stats is not None else ""
        store(db, channel, e.findtext("yt:videoId", "", NS), e.findtext("a:title", "", NS), e.findtext("a:published", "", NS),
              int(views) if views.isdigit() else None)


def api(db, path, key):
    db.execute("INSERT INTO api_calls (day, api, n) VALUES (?, 'youtube_units', 1) ON CONFLICT DO UPDATE SET n = n + 1", (TODAY,))
    body = fetch(f"{API}/{path}&key={key}")
    try:
        return json.loads(body) if body else None
    except ValueError:
        return None


def backfill(db, channel, playlist, key):
    """Full upload history; True when complete. Uploads playlist from channels.list, never derived from the ID."""
    if not playlist:
        found = api(db, f"channels?part=contentDetails&id={channel}", key)
        playlist = str(((found or {}).get("items") or [{}])[0].get("contentDetails", {}).get("relatedPlaylists", {}).get("uploads", ""))
        if not re.fullmatch(r"[A-Za-z0-9_-]{2,64}", playlist):
            return log(f"{channel}: no uploads playlist from channels.list")
        db.execute("UPDATE competitor_channels SET uploads_playlist = ? WHERE channel_id = ?", (playlist, channel))
    ids, token = [], ""
    for _ in range(CFG["max_pages"]):  # max_pages x 50 newest uploads; a longer history raises Attention below
        page = api(db, f"playlistItems?part=snippet&maxResults=50&playlistId={playlist}" + (f"&pageToken={token}" if token else ""), key)
        if not isinstance(page, dict):
            return incomplete(db, channel, "playlistItems.list did not answer")
        for item in page.get("items", []):
            s = item.get("snippet", {})
            vid = s.get("resourceId", {}).get("videoId")
            store(db, channel, vid, s.get("title"), s.get("publishedAt"), None)
            ids += [vid] if VIDEO_ID.fullmatch(str(vid)) else []
        token = str(page.get("nextPageToken") or "")
        if not token:
            break
        if not re.fullmatch(r"[A-Za-z0-9_-]{1,128}", token):
            return incomplete(db, channel, "odd page token from playlistItems.list")
    if token:  # pages left after max_pages: say so instead of truncating silently
        incomplete(db, channel, f"stopped at {CFG['max_pages'] * 50} Competitor videos, competitors.max_pages")
    else:
        db.execute("UPDATE attention SET resolved_at = datetime('now') WHERE slug = ? AND resolved_at IS NULL", (f"competitor-{channel}",))
    details(db, ids, key)
    return True


def incomplete(db, channel, why):
    """Attention for a Competitor whose history was cut off (reconcile leaves competitor-UC… items alone)."""
    log(f"{channel}: {why}; history incomplete")
    db.execute("INSERT OR IGNORE INTO attention (slug, message) VALUES (?, ?)",
               (f"competitor-{channel}", f"history incomplete ({why}); older Competitor videos are not counted"))


def details(db, ids, key):
    """Views and duration in seconds from videos.list, 50 IDs a call; every ID sent is stamped duration_asked_at."""
    db.executemany("UPDATE competitor_videos SET duration_asked_at = ? WHERE video_id = ?", [(TODAY, v) for v in ids])
    for i in range(0, len(ids), 50):
        found = api(db, f"videos?part=contentDetails,statistics&id={','.join(ids[i:i + 50])}", key)
        for v in (found or {}).get("items", []):
            views = str(v.get("statistics", {}).get("viewCount", ""))
            if views.isdigit():
                db.execute("UPDATE competitor_videos SET views = ? WHERE video_id = ?", (int(views), v["id"]))
            d = re.fullmatch(r"P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?", str(v.get("contentDetails", {}).get("duration", "")))
            if d:
                days, h, m, sec = (int(x or 0) for x in d.groups())
                db.execute("UPDATE competitor_videos SET duration_s = ? WHERE video_id = ?", (((days * 24 + h) * 60 + m) * 60 + sec, v["id"]))


def main():
    path = CONFIG_DIR / "competitors.txt"
    if not path.exists():
        return
    db = connect()
    key_file = CONFIG_DIR / "youtube-api"
    key = urllib.parse.quote(key_file.read_text().strip(), safe="") if key_file.exists() else None
    week_ago = (datetime.date.fromisoformat(TODAY) - datetime.timedelta(days=CFG["backfill_days"])).isoformat()
    for line in path.read_text().splitlines():
        channel = line.split("#", 1)[0].strip()
        if not channel:
            continue
        if not re.fullmatch(r"UC[A-Za-z0-9_-]{22}", channel):
            log(f"skipped {channel[:60]!r}: not a channel ID (UC + 22 characters)")
            continue
        db.execute("INSERT OR IGNORE INTO competitor_channels (channel_id) VALUES (?)", (channel,))
        rss(db, channel)
        row = db.execute("SELECT * FROM competitor_channels WHERE channel_id = ?", (channel,)).fetchone()
        if row["backfilled_at"] and row["backfilled_at"] > week_ago:
            continue
        if not key:
            log(f"{channel}: no YouTube API key; upload history not fetched")
        elif backfill(db, channel, row["uploads_playlist"], key):
            db.execute("UPDATE competitor_channels SET backfilled_at = ? WHERE channel_id = ?", (TODAY, channel))
        if key:  # new Competitor videos from RSS: their duration (Competitor Short or not); an unanswered one again after backfill_days
            details(db, [v for (v,) in db.execute("""SELECT video_id FROM competitor_videos WHERE channel_id = ? AND duration_s IS NULL
                AND (duration_asked_at IS NULL OR duration_asked_at <= ?) ORDER BY video_id""", (channel, week_ago))], key)
    for (channel,) in db.execute("SELECT channel_id FROM competitor_channels").fetchall():
        baseline(db, channel)


def baseline(db, channel):
    """Breakout baseline: the median views of its Competitor Shorts with known views; NULL (with why) when there are none."""
    views = [v for (v,) in db.execute(f"SELECT views FROM competitor_videos WHERE channel_id = ? AND views IS NOT NULL AND {SHORT}", (channel,))]
    source = f"median views of {len(views)} Competitor Shorts, {TODAY}" if views else f"no Competitor Shorts with known views, {TODAY}"
    db.execute("UPDATE competitor_channels SET median_views = ?, median_source = ? WHERE channel_id = ?",
               (statistics.median(views) if views else None, source, channel))


if __name__ == "__main__":
    main()
