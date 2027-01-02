#!/usr/bin/env python3
"""Distribution worker (ADR 0004; issue #11; plans/issue-11-gate2-distribution.md): each `gate2_approved` Short goes to
the Channel as a private Video that YouTube publishes at its publish_at, or that stays a private draft when it has none. No model and no MCP server: it reads only the DB
(the Packaging checked at Gate 2, the approved Script's Claims, final.mp4) and is the only reader of the YouTube token
file $SV_CONFIG_DIR/youtube-upload (JSON client_id, client_secret, refresh_token; written by bin/youtube-auth.py), which
must be mode 600 or nothing is sent.
- Resumable videos.insert, part snippet,status,paidProductPlacementDetails: title, a description of each Claim's source link
  and the AI-made line, privacyStatus private, publishAt only with a publish_at, selfDeclaredMadeForKids false,
  containsSyntheticMedia true, hasPaidProductPlacement false (sent because it has no default since 2026-11-16). Then
  thumbnails.set, and the Video is `scheduled`, a private draft too.
- Never twice: the session URI is stored in `uploads` (one row per Video) before any byte is sent, then the video id.
  A stored id is never sent again. A stored session is asked how far it got: finished gives the id, 308 resumes after the
  bytes YouTube has, a 5xx or network error is tried next run, and anything else Holds the Video: a session that ended
  without an id can't be told from one whose id was lost, so only the Founder's approval at Gate 2 starts a new one.
- Its Packaging is checked again before any byte is sent: a publish time passed (YouTube would publish at once) Holds it.
- No usable token (missing, not mode 600, refused: invalid_grant when revoked, or after 7 days while the consent screen
  is in Testing): one UPLOAD-auth Attention item, kept current, saying to run bin/youtube-auth.py; no Video is sent or Held.
- Other failures: one UPLOAD-<slug> Attention item, kept current; tried again next run.
Env: see lib/svdb.py; SV_CONFIG_DIR, SV_OAUTH_BASE (default https://oauth2.googleapis.com), SV_YOUTUBE_BASE (default
https://www.googleapis.com).
"""
import http.client, json, os, pathlib, re, sqlite3, stat, sys, urllib.parse

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "lib"))
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from svdb import MEDIA, clean, connect
from reconcile import packaging_errors, publish_time

TOKEN_FILE = pathlib.Path(os.environ.get("SV_CONFIG_DIR") or pathlib.Path.home() / ".config/signalveil") / "youtube-upload"
OAUTH = os.environ.get("SV_OAUTH_BASE") or "https://oauth2.googleapis.com"
YOUTUBE = os.environ.get("SV_YOUTUBE_BASE") or "https://www.googleapis.com"
AI_LINE = "The voice and some visuals in this video are AI-made."
HELD = "Held before YouTube: "


def log(msg):
    print(f"distribute: {msg}", file=sys.stderr)


def attention(db, slug, message):
    """One open item per Video, kept current, never a new one each run."""
    if not db.execute("UPDATE attention SET message = ? WHERE slug = ? AND resolved_at IS NULL", (message, f"UPLOAD-{slug}")).rowcount:
        db.execute("INSERT INTO attention (slug, message) VALUES (?, ?)", (f"UPLOAD-{slug}", message))


def resolve(db, slug):
    db.execute("UPDATE attention SET resolved_at = datetime('now') WHERE slug = ? AND resolved_at IS NULL", (f"UPLOAD-{slug}",))


def hold(db, slug, why):
    db.execute("UPDATE videos SET state = 'flagged', hold = ?, updated_at = datetime('now') WHERE slug = ? AND state = 'gate2_approved'",
               (HELD + why, slug))
    resolve(db, slug)  # reconcile shows the Hold in Attention
    log(f"{slug}: Held: {why}")


def request(method, url, body=b"", headers=(), length=None):
    """(status, headers, body). body may be an open file; Content-Length is always set, so nothing is sent chunked."""
    u = urllib.parse.urlsplit(url)
    conn = (http.client.HTTPSConnection if u.scheme == "https" else http.client.HTTPConnection)(u.hostname, u.port, timeout=300)
    try:
        conn.request(method, u.path + (f"?{u.query}" if u.query else ""), body=body,
                     headers={**dict(headers), "Content-Length": str(len(body) if length is None else length)})
        r = conn.getresponse()
        return r.status, r.headers, r.read()
    finally:
        conn.close()


def credentials():
    """(the token file's JSON, None), or (None, why) unless it is a file only its owner can read."""
    try:
        mode = stat.S_IMODE(TOKEN_FILE.stat().st_mode)
    except OSError:
        return None, f"{TOKEN_FILE} is missing; run bin/youtube-auth.py once"
    if mode & 0o077:
        return None, f"{TOKEN_FILE} must be mode 600 (chmod 600 it)"
    return json.loads(TOKEN_FILE.read_text()), None


def access_token(cred):
    form = urllib.parse.urlencode({"client_id": cred["client_id"], "client_secret": cred["client_secret"],
                                   "refresh_token": cred["refresh_token"], "grant_type": "refresh_token"}).encode()
    status, _, body = request("POST", f"{OAUTH}/token", form, [("Content-Type", "application/x-www-form-urlencoded")])
    if status != 200:
        try:
            error = json.loads(body).get("error")
        except ValueError:
            error = None
        raise RuntimeError(f"Google refused the YouTube token (HTTP {status}{f', {error}' if error else ''}); run bin/youtube-auth.py "
                           "again (a consent screen left in Testing expires it after 7 days: publish it)")
    return json.loads(body)["access_token"]


def same_origin(uri):
    a, b = urllib.parse.urlsplit(uri), urllib.parse.urlsplit(YOUTUBE)
    return (a.scheme, a.hostname, a.port) == (b.scheme, b.hostname, b.port)


def description(script):
    urls = [u for u in dict.fromkeys(c["source_url"] for c in script["claims"]) if not re.search(r"[<>\s]", u)]  # YouTube refuses < and >
    return "Sources:\n" + "\n".join(urls) + "\n\n" + AI_LINE


def start(row, auth, size):
    """A new resumable session for the Video: its URI. No video exists on YouTube until every byte is sent."""
    meta = {"snippet": {"title": row["title"], "description": description(json.loads(row["script"]))},
            "status": {"privacyStatus": "private", "selfDeclaredMadeForKids": False, "containsSyntheticMedia": True},
            "paidProductPlacementDetails": {"hasPaidProductPlacement": False}}
    if row["publish_at"]:  # without one it is a private draft: nothing publishes it but the Founder
        meta["status"]["publishAt"] = publish_time(row["publish_at"]).astimezone().isoformat()
    status, headers, _ = request("POST", f"{YOUTUBE}/upload/youtube/v3/videos?uploadType=resumable&part=snippet,status,paidProductPlacementDetails",
                                 json.dumps(meta).encode(), [auth, ("Content-Type", "application/json; charset=UTF-8"),
                                                             ("X-Upload-Content-Length", str(size)), ("X-Upload-Content-Type", "video/mp4")])
    uri = headers.get("Location")
    if status != 200 or not uri:
        raise RuntimeError(f"YouTube answered HTTP {status} when asked for a session")
    if not same_origin(uri):  # the token and the file go only to YouTube's own host
        raise RuntimeError(f"YouTube's session is not on {YOUTUBE}; nothing was sent to it")
    return uri


def send_bytes(uri, auth, path, offset, size):
    with open(path, "rb") as f:
        f.seek(offset)
        headers = [auth, ("Content-Type", "video/mp4")] + ([("Content-Range", f"bytes {offset}-{size - 1}/{size}")] if offset else [])
        status, _, body = request("PUT", uri, f, headers, length=size - offset)
    if status in (200, 201):
        return json.loads(body)["id"]
    raise RuntimeError(f"YouTube answered HTTP {status} while the Video was sent; it resumes next run")


def send(db, row, auth):
    slug, path = row["slug"], pathlib.Path(row["file"])
    size = path.stat().st_size
    vid, uri, offset = row["video_id"], row["session_uri"], 0
    if vid is None and uri:  # a stored session: how far did it get?
        status, headers, body = request("PUT", uri, b"", [auth, ("Content-Range", f"bytes */{size}")])
        if status in (200, 201):
            vid = json.loads(body)["id"]
        elif status == 308:
            m = re.fullmatch(r"bytes=0-(\d+)", headers.get("Range") or "")
            offset = int(m.group(1)) + 1 if m else 0  # inclusive; no Range: nothing arrived
        elif status >= 500:
            raise RuntimeError(f"YouTube answered HTTP {status} when asked how far the Video got")
        else:
            return hold(db, slug, f"YouTube ended the session sending it (HTTP {status}) without giving it an id. Look for it in "
                                  "YouTube Studio; if it is not there, move this file to approved/ to send it again, or to rejected/.")
    if vid is None:
        if errs := packaging_errors(slug, row["title"], row["thumbnail"], row["publish_at"]):
            return hold(db, slug, "; ".join(errs) + ". Fix it in this file and move it to approved/ again, or to rejected/ to reject it.")
        if not uri:
            uri = start(row, auth, size)
            try:
                db.execute("INSERT INTO uploads (slug, session_uri) VALUES (?, ?)", (slug, uri))
            except sqlite3.IntegrityError:  # another run stored its session first; this one is dropped unsent
                return log(f"{slug}: another run is sending it")
        vid = send_bytes(uri, auth, path, offset, size)
        db.execute("UPDATE uploads SET video_id = ? WHERE slug = ?", (vid, slug))
    if row["thumbnail"]:
        f = MEDIA / slug / row["thumbnail"]
        status, _, _ = request("POST", f"{YOUTUBE}/upload/youtube/v3/thumbnails/set?videoId={urllib.parse.quote(vid)}", f.read_bytes(),
                               [auth, ("Content-Type", "image/png" if f.suffix.lower() == ".png" else "image/jpeg")])
        if status != 200:
            raise RuntimeError(f"it is on YouTube ({vid}, private) but its thumbnail was refused (HTTP {status}); "
                               "only the thumbnail is tried again")
    db.execute("UPDATE videos SET state = 'scheduled', updated_at = datetime('now') WHERE slug = ? AND state = 'gate2_approved'", (slug,))
    resolve(db, slug)
    log(f"{slug}: on YouTube as {vid}, private, {'published at ' + row['publish_at'] if row['publish_at'] else 'a draft with no publish time'}")


def main():
    db = connect()
    db.execute("""UPDATE attention SET resolved_at = datetime('now') WHERE slug GLOB 'UPLOAD-*' AND resolved_at IS NULL
                  AND slug != 'UPLOAD-auth' AND substr(slug, 8) NOT IN (SELECT slug FROM videos WHERE state = 'gate2_approved')""")
    rows = db.execute("""SELECT v.slug, p.title, p.thumbnail, p.publish_at, a.file, s.script, u.session_uri, u.video_id
                         FROM videos v JOIN packaging p USING (slug) JOIN assemblies a USING (slug) JOIN scripts s USING (slug)
                         LEFT JOIN uploads u USING (slug) WHERE v.state = 'gate2_approved' AND v.kind = 'short' ORDER BY v.slug""").fetchall()
    if not rows:
        return
    cred, why = credentials()
    try:
        if why:
            raise RuntimeError(why)
        auth = ("Authorization", f"Bearer {access_token(cred)}")
    except Exception as e:  # one item for the token, not one per Video; nothing is sent or Held
        attention(db, "auth", f"no Video is sent to YouTube: {clean(str(e))[:250]}")
        sys.exit(f"distribute: {e}")
    resolve(db, "auth")
    for row in rows:
        try:
            send(db, row, auth)
        except Exception as e:  # one bad Video must not stop the others; it is tried again next run
            log(f"{row['slug']}: {e!r}")
            attention(db, row["slug"], f"not sent to YouTube yet: {clean(str(e))[:200]}; tried again next run")


if __name__ == "__main__":
    main()
