#!/usr/bin/env bash
# sv-claude prints only the reply's text, fails on an error reply, and logs each call; scripts.py reads a repo's README.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL: $*"; exit 1; }
export CLAUDE=$t/claude SV_STATE_DIR=$t/state SV_CONFIG_DIR=$t/cfg VAULT=$t/vault SV_SLUG=a-video
mkdir -m 700 "$SV_CONFIG_DIR"
printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "%s/args"; cat > /dev/null; cat "%s/reply"; exit $(cat "%s/code")\n' "$t" "$t" "$t" > "$t/claude"; chmod +x "$t/claude"
db=$SV_STATE_DIR/opportunities.db
call() { printf '%s' "$1" > "$t/reply"; echo "${2:-0}" > "$t/code"; "$repo/bin/sv-claude" script <<< "the input" 2> "$t/err"; }
OK='{"type":"result","is_error":false,"result":"{\"a\": \"é\"}","usage":{"input_tokens":5,"cache_creation_input_tokens":20,"cache_read_input_tokens":300,"output_tokens":7},"modelUsage":{"model-x":{}}}'

[ "$(call "$OK")" = '{"a": "é"}' ] || fail "reply text wrong"
[ ! -e "$db" ] || fail "a model call created the state database"
python3 -B -c 'import sys; sys.path.insert(0, sys.argv[1]); import svdb; svdb.connect()' "$repo/lib"
call "$OK" > /dev/null
[ "$(grep -A1 -x -- '--output-format' "$t/args" | tail -1)" = json ] || fail "the CLI not asked for JSON"
want="script|a-video|$(printf 'the input\n' | sha256sum | cut -d' ' -f1)|model-x|325|7|0"
[ "$(sqlite3 "$db" "SELECT worker, slug, input_sha256, model, tokens_in, tokens_out, exit_code FROM model_calls")" = "$want" ] \
  || fail "call logged as $(sqlite3 "$db" "SELECT * FROM model_calls"), not $want"
# an error reply fails the call even when the CLI exits 0; the CLI's own code is kept
call '{"type":"result","is_error":true,"result":"rate limit"}' > /dev/null && fail "an error reply passed"
grep -q 'rate limit' "$t/err" || fail "the error's reason is not on stderr"
code=0; call 'not json' 3 > /dev/null || code=$?
[ "$code" = 3 ] || fail "exit code 3 became $code"
[ "$(sqlite3 "$db" "SELECT group_concat(exit_code) FROM model_calls")" = 0,1,3 ] || fail "failed calls not logged with their codes"
# a log that can't be written doesn't fail the call
sqlite3 "$db" "DROP TABLE model_calls"
[ "$(call "$OK")" = '{"a": "é"}' ] && grep -q 'not logged' "$t/err" || fail "a call failed with its log"

# --- scripts.read_source: a repo's README, else the page; every other URL as it is
SV_RESOLVE='*=93.184.216.34' python3 -B - "$repo" <<'PY' || fail "read_source"
import sys
sys.path[:0] = [sys.argv[1] + "/bin", sys.argv[1] + "/lib"]
import scripts
pages, asked = {}, []
scripts.fetch = lambda url, max_bytes=-1, pin=None: asked.append((url, pin)) or pages.get(url)
def check(got, want):
    if got != want: sys.exit(f"expected {want!r}, got {got!r}")
raw, page = "https://raw.githubusercontent.com/acme/leak/HEAD/README.md", "https://github.com/acme/leak"
pages.update({raw: "readme", page: "page", page + "/releases": "releases"})
check(scripts.read_source(page), "readme")
check(scripts.read_source(page + ".git/"), "readme")
check(scripts.read_source(page + "/releases"), "releases")
del pages[raw]
check(scripts.read_source(page), "page")
check([u for u, _ in asked], [raw, raw, page + "/releases", raw, page])
check({p for _, p in asked}, {"93.184.216.34"})
check(scripts.page_text("<h1>Fast</h1> under <10 ms\n> quoted <b>text</b>"), "Fast under <10 ms > quoted text")
PY
echo "model_call_test: ok"
