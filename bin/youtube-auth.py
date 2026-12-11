#!/usr/bin/env python3
"""One-time YouTube sign-in for the Distribution worker (issue #11), run by the Founder on this machine.
Reads the OAuth client Google gives for a Desktop app, $SV_CONFIG_DIR/youtube-client.json (mode 600), prints a Google
sign-in URL asking for the youtube.upload scope only, waits for Google's redirect on a 127.0.0.1 port (PKCE and a state
check), and writes $SV_CONFIG_DIR/youtube-upload (client_id, client_secret, refresh_token), mode 600, read only by
bin/distribute.py. Env: SV_CONFIG_DIR, SV_OAUTH_BASE (token endpoint base, default https://oauth2.googleapis.com).
"""
import base64, hashlib, http.server, json, os, pathlib, secrets, stat, sys, urllib.parse, urllib.request

CONFIG = pathlib.Path(os.environ.get("SV_CONFIG_DIR") or pathlib.Path.home() / ".config/signalveil")
OAUTH = os.environ.get("SV_OAUTH_BASE") or "https://oauth2.googleapis.com"
SCOPE = "https://www.googleapis.com/auth/youtube.upload"


def main():
    client_file = CONFIG / "youtube-client.json"
    if not client_file.is_file() or stat.S_IMODE(client_file.stat().st_mode) & 0o077:
        sys.exit(f"youtube-auth: {client_file} must exist with mode 600 (Google Cloud console: OAuth client, Desktop app, download JSON)")
    client = json.loads(client_file.read_text())["installed"]
    verifier = secrets.token_urlsafe(64)
    challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()
    state, got = secrets.token_urlsafe(16), {}

    class Redirect(http.server.BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def do_GET(self):
            q = dict(urllib.parse.parse_qsl(urllib.parse.urlsplit(self.path).query))
            ok = q.get("state") == state and "code" in q
            if ok:
                got["code"] = q["code"]
            self.send_response(200 if ok else 400)
            self.end_headers()
            self.wfile.write(b"Signed in; you can close this tab." if ok else b"Not the sign-in this script asked for.")

    srv = http.server.HTTPServer(("127.0.0.1", 0), Redirect)
    redirect = f"http://127.0.0.1:{srv.server_port}"
    url = "https://accounts.google.com/o/oauth2/v2/auth?" + urllib.parse.urlencode({
        "client_id": client["client_id"], "redirect_uri": redirect, "response_type": "code", "scope": SCOPE,
        "access_type": "offline", "prompt": "consent", "state": state, "code_challenge": challenge, "code_challenge_method": "S256"})
    print(f"Open this URL, sign in as the Channel's owner and allow uploads:\n{url}", flush=True)
    while "code" not in got:  # a request without this sign-in's state is answered and ignored
        srv.handle_request()
    form = urllib.parse.urlencode({"code": got["code"], "client_id": client["client_id"], "client_secret": client["client_secret"],
                                   "redirect_uri": redirect, "grant_type": "authorization_code", "code_verifier": verifier}).encode()
    with urllib.request.urlopen(urllib.request.Request(f"{OAUTH}/token", data=form), timeout=30) as r:
        reply = json.loads(r.read())
    if "refresh_token" not in reply:
        sys.exit("youtube-auth: Google gave no refresh token; remove the app's access at myaccount.google.com and run this again")
    out = CONFIG / "youtube-upload"
    fd = os.open(out, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    os.fchmod(fd, 0o600)  # an existing file keeps its mode through O_CREAT
    with os.fdopen(fd, "w") as f:
        json.dump({"client_id": client["client_id"], "client_secret": client["client_secret"], "refresh_token": reply["refresh_token"]}, f)
    print(f"Wrote {out} (mode 600).")


if __name__ == "__main__":
    main()
