#!/usr/bin/env bash
# ADR 0001 invariants: feed, source and comment text never reaches a tool-holding worker. No real claude call.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL: $*"; exit 1; }
cd "$repo"

# --- static: one gateway, minimal tool lists
callers=$(grep -rlE '(\$CLAUDE|shims/claude|(^|[^-])\bclaude +-p)' bin lib | grep -vx 'bin/sv-claude' || true)
[ -z "$callers" ] || fail "claude called outside bin/sv-claude: $callers"
grep -rqi 'miniflux' bin lib mcp && fail "pipeline must hold no Miniflux key or server"
for j in mcp/agents/*.json; do
  w=${j%.json}
  [ -f "$w.tools" ] && [ -f "$w.input-re" ] || fail "$j lacks .tools or .input-re"
  jq -e '.mcpServers | length > 0' "$j" >/dev/null || fail "$j has no servers"
  servers=$(jq -r '.mcpServers | keys[]' "$j")
  while read -r tool; do
    srv=$(sed -E 's/^mcp__([^_]+)__.*/\1/' <<< "$tool")
    grep -qx "$srv" <<< "$servers" || fail "$w.tools: $tool is not from a server in $j"
    grep -qiE 'publish|upload|update_video|comment|reply|social_post|tiktok|delete|remove' <<< "$tool" \
      && fail "$w.tools: write/publish/comment tool $tool"
  done < "$w.tools"
  [ "$(basename "$w")" = production ] || ! grep -qi higgsfield "$j" "$w.tools" || fail "$j: only production may hold Higgsfield"
done

# --- dynamic: hostile feed fixtures through the gateway with a fake claude
printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "%s/args"; cat > "%s/stdin"; echo fake-reply\n' "$t" "$t" > "$t/claude"
chmod +x "$t/claude"
mkdir -m 700 "$t/cfg"
run() { rm -f "$t/args" "$t/stdin"; CLAUDE=$t/claude SV_CONFIG_DIR=$t/cfg bin/sv-claude "$@"; }
n=0
for f in tests/hostile_feed/*.json; do
  n=$((n+1))
  for j in mcp/agents/*.json; do
    w=$(basename "${j%.json}")
    run "$w" < "$f" > /dev/null 2>&1 && fail "tool-holding worker $w accepted hostile fixture $f"
    [ -e "$t/args" ] && fail "claude was started for $w with $f"
    jq -r '.title, .content' "$f" | run "$w" > /dev/null 2>&1 && fail "$w accepted raw text of $f"
  done
  run opportunities < "$f" > /dev/null || fail "tool-less worker failed on $f"
  grep -qx -- '--strict-mcp-config' "$t/args" || fail "tool-less run without --strict-mcp-config"
  grep -qx -- '--mcp-config' "$t/args" && fail "tool-less run got an MCP config"
  grep -qx -- '--allowedTools' "$t/args" && fail "tool-less run got allowed tools"
  [ "$(grep -A1 -x -- '--tools' "$t/args" | tail -1)" = "" ] || fail "tool-less run has built-in tools"
  grep -q 'evil.example' "$t/stdin" || fail "tool-less worker did not receive its input"
done
[ "$n" -ge 3 ] || fail "expected ≥3 hostile fixtures, found $n"

# a valid query does reach a tool-holding worker, with only its tools
printf 'cursor ai editor\nrust async runtime\n' | run enrich > /dev/null || fail "enrich refused clean queries"
grep -qx -- "$repo/mcp/agents/enrich.json" "$t/args" || fail "enrich ran without its MCP config"
grep -qx -- 'mcp__vidiq__vidiq_balance,mcp__vidiq__vidiq_keyword_research,mcp__vidiq__vidiq_outliers' "$t/args" \
  || fail "enrich allowed tools wrong"

# --- secrets: refuse group/other-readable credential files, naming them
echo k > "$t/cfg/youtube-upload"; chmod 644 "$t/cfg/youtube-upload"
out=$(run opportunities <<< x 2>&1) && fail "started with a 644 credential file"
grep -q youtube-upload <<< "$out" || fail "refusal did not name the file"
chmod 600 "$t/cfg/youtube-upload"
run opportunities <<< x > /dev/null || fail "refused a mode-600 credential file"
(. lib/secrets.sh; SV_CONFIG_DIR=$t/cfg; [ "$(sv_secret youtube-upload)" = k ]) || fail "sv_secret did not read its file"
echo "invariants_test: ok"
