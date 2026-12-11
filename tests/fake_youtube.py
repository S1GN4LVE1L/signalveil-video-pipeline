#!/usr/bin/env python3
"""Fake Google OAuth and YouTube upload endpoint for distribute_test.sh. Usage: fake_youtube.py <dir>.
Listens on 127.0.0.1 (port written to <dir>/port). Every request is logged as one JSON line to <dir>/http.log.
Switch files in <dir>, each used once: interrupt (the next upload keeps 1000 bytes and answers 503), expire (the next status
query answers 404), busy (the next status query answers 503), elsewhere (the next session's Location names host localhost), slow (the next session answer waits 1 s), revoked (the next token refresh answers 400 invalid_grant).
Bytes received per session: <dir>/received-<n>."""
import http.server, json, pathlib, sys, threading, time, urllib.parse

D = pathlib.Path(sys.argv[1])
lock = threading.Lock()
sessions = {}  # n -> {size, got, done}


def take(name):
    with lock:
        f = D / name
        if f.exists():
            f.unlink()
            return True
    return False


class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def reply(self, code, body=b"", headers=()):
        self.send_response(code)
        for k, v in headers:
            self.send_header(k, v)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def handle_one(self):
        u = urllib.parse.urlsplit(self.path)
        q = dict(urllib.parse.parse_qsl(u.query))
        n = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(n)
        entry = {"method": self.command, "path": u.path, "query": q, "host": self.headers.get("Host"),
                 "auth": self.headers.get("Authorization"), "type": self.headers.get("Content-Type"),
                 "range": self.headers.get("Content-Range"), "chunked": "Transfer-Encoding" in self.headers,
                 "length": n, "x_length": self.headers.get("X-Upload-Content-Length")}
        if u.path == "/token" or self.command == "POST" and "videos" in u.path:
            entry["body"] = body.decode()
        with lock, open(D / "http.log", "a") as log:
            log.write(json.dumps(entry) + "\n")
        if u.path == "/token":
            form = dict(urllib.parse.parse_qsl(body.decode()))
            if form.get("client_id") != "cid" or form.get("client_secret") != "csecret":
                return self.reply(401)
            if form.get("grant_type") == "refresh_token" and take("revoked"):
                return self.reply(400, b'{"error": "invalid_grant", "error_description": "Token has been expired or revoked."}')
            if form.get("grant_type") == "refresh_token" and form.get("refresh_token") == "rt":
                return self.reply(200, b'{"access_token": "at", "expires_in": 3599}')
            if form.get("grant_type") == "authorization_code" and form.get("code") == "good":
                return self.reply(200, b'{"access_token": "at", "refresh_token": "rt-new", "scope": "x"}')
            return self.reply(400)
        if entry["auth"] != "Bearer at":
            return self.reply(401)
        if self.command == "POST" and u.path == "/upload/youtube/v3/videos" and q.get("uploadType") == "resumable":
            if take("slow"):
                time.sleep(1)
            with lock:
                k = len(sessions) + 1
                sessions[k] = {"size": int(entry["x_length"]), "got": b"", "done": None}
            host = "localhost" if take("elsewhere") else "127.0.0.1"
            loc = f"http://{host}:{self.server.server_port}/upload/youtube/v3/videos?uploadType=resumable&upload_id={k}"
            return self.reply(200, headers=[("Location", loc)])
        if self.command == "PUT" and u.path == "/upload/youtube/v3/videos" and "upload_id" in q:
            s = sessions[int(q["upload_id"])]
            r = entry["range"] or ""
            if r.startswith("bytes */"):
                if take("expire"):
                    return self.reply(404)
                if take("busy"):
                    return self.reply(503)
                if s["done"]:
                    return self.reply(200, s["done"])
                return self.reply(308, headers=[("Range", f"bytes=0-{len(s['got']) - 1}")] if s["got"] else [])
            first = int(r.split()[1].split("-")[0]) if r else 0
            if first != len(s["got"]):
                return self.reply(400)
            if take("interrupt"):
                body = body[:1000]
                s["got"] += body
                (D / f"received-{q['upload_id']}").write_bytes(s["got"])
                return self.reply(503)
            s["got"] += body
            (D / f"received-{q['upload_id']}").write_bytes(s["got"])
            if len(s["got"]) != s["size"]:
                return self.reply(400)
            s["done"] = json.dumps({"kind": "youtube#video", "id": f"vid-{q['upload_id']}"}).encode()
            return self.reply(201, s["done"])
        if self.command == "POST" and u.path == "/upload/youtube/v3/thumbnails/set" and q.get("videoId"):
            return self.reply(200, b'{"kind": "youtube#thumbnailSetResponse"}')
        return self.reply(404)

    do_GET = do_POST = do_PUT = handle_one


srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
(D / "port").write_text(str(srv.server_port))
srv.serve_forever()
