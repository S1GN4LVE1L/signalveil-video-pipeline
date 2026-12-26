#!/usr/bin/env python3
"""model_call.py <worker> <exit code> <seconds> <reply file> < input: the end of bin/sv-claude.
Prints the text of the CLI's JSON reply (a reply in any other form as it is), logs the call in model_calls and exits with the
CLI's code, or 1 when the reply is an error that the CLI exited 0 on. A log that can't be written never fails the call.
No state database yet: nothing is logged."""
import hashlib, json, os, pathlib, sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from svdb import DB, connect

worker, code, seconds, path = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), pathlib.Path(sys.argv[4])
sent, raw = sys.stdin.buffer.read(), path.read_bytes()
try:
    got = json.loads(raw)
except ValueError:
    got = None
if not (isinstance(got, dict) and got.get("type") == "result"):
    got = {}
if got:
    raw = (str(got.get("result") or "") + "\n").encode()
    if got.get("is_error"):
        code = code or 1
if code:
    sys.stderr.buffer.write(raw[:300])  # callers log stderr's start as the reason
sys.stdout.buffer.write(raw)  # on a failure too, as the CLI does: callers go by the exit code
sys.stdout.flush()
if DB.exists():
    used = got.get("usage") or {}
    try:
        connect().execute("""INSERT INTO model_calls (worker, slug, input_sha256, model, tokens_in, tokens_out, seconds, exit_code)
                             VALUES (?, ?, ?, ?, ?, ?, ?, ?)""",
                          (worker, os.environ.get("SV_SLUG"), hashlib.sha256(sent).hexdigest(), ", ".join(got.get("modelUsage") or {}) or None,
                           sum(used.get(k) or 0 for k in ("input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens")) if used else None,
                           used.get("output_tokens"), seconds, code))
    except Exception as e:
        print(f"sv-claude: call not logged: {e!r}", file=sys.stderr)
sys.exit(code)
