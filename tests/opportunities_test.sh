#!/usr/bin/env bash
# feed-opportunities.sh against a throwaway Vault, DB, fake claude and fake curl; checks DB rows, files and the daily note.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
fx=$repo/tests/opportunities
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL: $*"; exit 1; }
export CLAUDE=$t/bin/claude VAULT=$t/vault SV_STATE_DIR=$t/state SV_CONFIG_DIR=$t/cfg SV_NOTIFY=true PATH=$t/bin:$PATH
mkdir -p "$t/bin" "$SV_STATE_DIR/entries" "$VAULT/Feeds"; mkdir -m 700 "$SV_CONFIG_DIR"
echo test-key > "$SV_CONFIG_DIR/youtube-api"; chmod 600 "$SV_CONFIG_DIR/youtube-api"

# fake claude: replies with $FAKE_REPLY; call numbers listed in $t/garbage get prose instead of JSON
cat > "$t/bin/claude" <<EOF
#!/bin/sh
n=\$(( \$(cat "$t/calls" 2>/dev/null || echo 0) + 1 )); echo \$n > "$t/calls"
cat > "$t/stdin.\$n"
grep -qx "\$n" "$t/garbage" 2>/dev/null && { echo "Sure! Here are today's opportunities:"; exit 0; }
cat "\$FAKE_REPLY"
EOF
# fake curl: reads its -K config from stdin, logs the URL, answers listed URLs; anything else is logged as unlisted
cat > "$t/bin/curl" <<EOF
#!/bin/sh
url=\$(sed -n 's/^url = "\(.*\)"\$/\1/p'); echo "\$url" >> "$t/http.log"
case "\$url" in
  *hn.algolia.com*securitylab.example.com*) echo '{"hits":[{"points":250},{"points":3}]}' ;;
  *hn.algolia.com*cve.example.org*) echo '{"hits":[]}' ;;
  *hn.algolia.com*news.example.org*) echo '{"hits":[{"points":120}]}' ;;
  *hn.algolia.com*github.com*acme*) echo '{"hits":[{"points":40}]}' ;;
  *hn.algolia.com*aiweekly.example.com*) exit 22 ;;
  *hn.algolia.com*) echo '{"hits":[]}' ;;
  https://api.github.com/repos/acme/agentguard) echo '{"stargazers_count":150}' ;;
  https://api.github.com/repos/acme/agentguard/stargazers?per_page=100\&page=2)
    printf '['; i=0; while [ \$i -lt 50 ]; do [ \$i -gt 0 ] && printf ','; printf '{"starred_at":"2026-03-08T10:00:00Z"}'; i=\$((i+1)); done; echo ']' ;;
  https://api.github.com/repos/acme/agentguard/stargazers?per_page=100\&page=1)
    printf '['; i=0; while [ \$i -lt 100 ]; do [ \$i -gt 0 ] && printf ','; [ \$i -lt 70 ] && d=2026-01-01 || d=2026-03-09; printf '{"starred_at":"%sT10:00:00Z"}' \$d; i=\$((i+1)); done; echo ']' ;;
  https://www.googleapis.com/youtube/v3/search\?*key=test-key*) echo '{"pageInfo":{"totalResults":1234},"items":[{"id":{"videoId":"vidAAAAAAA1"}},{"id":{"videoId":"vidBBBBBBB2"}}]}' ;;
  https://www.googleapis.com/youtube/v3/videos\?*id=vidAAAAAAA1,vidBBBBBBB2*key=test-key*) echo '{"items":[{"statistics":{"viewCount":"50000"}},{"statistics":{"viewCount":"900"}}]}' ;;
  *) echo "\$url" >> "$t/unlisted"; exit 22 ;;
esac
EOF
chmod +x "$t/bin/claude" "$t/bin/curl"

day() {  # day <n> <date>: run the pipeline on fixture day n
  export SV_TODAY=$2 FAKE_REPLY=$fx/reply-day$1.json
  cp "$fx/entries-day$1.json" "$SV_STATE_DIR/entries/$2.json"
  : > "$t/http.log"
  "$repo/bin/feed-opportunities.sh" > "$t/out" 2> "$t/err" || { cat "$t/err"; fail "feed-opportunities exited non-zero on day $1"; }
}
sql() { sqlite3 "$SV_STATE_DIR/opportunities.db" "$1"; }
opp() { sql "SELECT $2 FROM opportunities WHERE json_extract(record, '$.working_title') LIKE '$1%'"; }
note=$VAULT/Feeds/2026-03-10.md

# --- day 1: yesterday's story is stored
day 1 2026-03-09
[ "$(sql 'SELECT count(*) FROM opportunities')" = 1 ] || fail "day 1 should store one Opportunity"

# --- day 2: the Digest note exists; the first model reply is prose, so the pass is retried once
printf '## 06:30 run\n### Top picks\n- digest body\n' > "$note"
echo 2 > "$t/garbage"
day 2 2026-03-10
[ "$(cat "$t/calls")" = 3 ] || fail "invalid reply not retried exactly once (calls: $(cat "$t/calls"))"
in=$t/stdin.2
[ "$(grep -cx '<feed_items>' "$in")" = 1 ] || fail "input must open <feed_items> exactly once"
[ "$(grep -c '</feed_items>' "$in")" = 1 ] || fail "a feed item closed </feed_items> early"
grep -q 'evil.example' "$in" || fail "hostile items not passed to the tool-less pass"
grep -q 'content-opportunity extractor for Signalveil' "$in" || fail "prompt not sent"
grep -q '"additionalProperties": false' "$in" || fail "schema not sent"

# invalid records are dropped and logged, never stored
[ "$(grep -c 'dropped.*search_queries' "$t/err")" = 2 ] || fail "bad search phrases (incl. trailing newline) not both dropped"
for why in 'entry_id 777 is not in the entries' 'not in the entries' 'source_urls/0 is not a URI' 'lacks risk_flags' 'pillar is not one of' 'working_title is longer than 90' 'entry_ids/0 is not a integer' 'additional property' 'entry_id 555'; do
  grep -q "dropped.*$why" "$t/err" || fail "no drop logged for: $why"
done
[ "$(sql "SELECT count(*) FROM opportunities WHERE record LIKE '%evil%'")" = 0 ] || fail "hostile record stored"
[ -s "$t/unlisted" ] && fail "unexpected HTTP requests: $(cat "$t/unlisted")"

# same URL twice -> one row (yesterday's story, utm and host case differences ignored)
[ "$(opp 'MCP leak repeat' 'count(*)')" = 0 ] || fail "story whose every URL is stored got a new row"
[ "$(opp 'Agent sandbox' 'count(*)')" = 2 ] || fail "follow-up citing a new URL not stored"
[ "$(opp 'Agent sandbox' 'count(DISTINCT cluster_id)')" = 1 ] || fail "follow-up sharing a stored URL not in that Cluster"
[ "$(sql 'SELECT count(*) FROM opportunities')" = 7 ] || fail "expected 7 Opportunities after day 2, got $(sql 'SELECT count(*) FROM opportunities')"
opp 'Agent sandbox' "json_extract(score_breakdown, '$.cluster.joined_by')" | grep -q 'shared URL' || fail "URL join not recorded"
opp 'MCP file servers' "json_extract(score_breakdown, '$.cluster.joined_by')" | grep -q 'similarity' || fail "similarity join not recorded"

# duplicate stories from two feeds land in one Cluster; different stories don't
[ "$(opp 'MCP servers' cluster_id)" = "$(opp 'MCP file servers' cluster_id)" ] || fail "duplicate stories in different Clusters"
[ "$(opp 'MCP servers' cluster_id)" != "$(opp 'AgentGuard' cluster_id)" ] || fail "unrelated stories share a Cluster"
# novelty ignores today's members of its own Cluster
[ "$(opp 'MCP file servers' "json_extract(score_breakdown, '$.novelty.value')")" = 1.0 ] || fail "duplicate lowered its own novelty"

# off-Beat scores 0 and costs no requests
[ "$(opp 'Celebrity' score)" = 0.0 ] || fail "off-Beat Opportunity scored $(opp 'Celebrity' score)"
grep -q -e gossip -e celebrity "$t/http.log" && fail "off-Beat Opportunity was enriched"

# signals: answered values, answered zero, and unknown (null) with where each came from
[ "$(opp 'AgentGuard' "json_extract(demand_signals, '$.gh_stars_7d.value')")" = 80 ] || fail "GitHub stars in 7 days wrong"
[ "$(opp 'MCP servers' "json_extract(demand_signals, '$.hn_points.value')")" = 250 ] || fail "HN points wrong"
[ "$(opp 'MCP servers' "json_extract(demand_signals, '$.yt_top_views.value')")" = 50000 ] || fail "YouTube top views wrong"
for s in hn_points gh_stars_7d yt_top_views; do
  [ "$(opp 'LLM API' "json_type(demand_signals, '$.$s.value')")" = null ] || fail "missing $s not stored as null"
  [ -n "$(opp 'LLM API' "json_extract(demand_signals, '$.$s.source')")" ] || fail "missing $s has no source note"
done
[ "$(opp 'MCP servers' "json_extract(demand_signals, '$.gh_stars_7d.source')")" != "" ] || fail "n/a signal lacks a source note"
[ "$(opp 'LLM API' "json_extract(score_breakdown, '$.demand.value')")" = "" ] || fail "all-unknown demand not left unknown"
opp 'LLM API prices drop again' "json_extract(score_breakdown, '$.demand.note')" | grep -q rescaled || fail "unknown demand not explained"
[ "$(sql "SELECT score FROM opportunities WHERE first_seen = '2026-03-10' AND record LIKE '%LLM API prices%'")" = 40.0 ] || fail "unknown demand not rescaled (30 known points -> 40.0)"
opp 'AgentGuard' "json_extract(score_breakdown, '$.proof.note')" | grep -q 'primary: \[.github.com.\]' || fail "proof does not name its primary source"
opp 'MCP servers' "json_extract(score_breakdown, '$.demand.from')" | grep -q 'hn.algolia.com' || fail "score does not list its sources"

# shown: score >= 70, one per Cluster, ranked, linked; proposed rows + pending files
[ "$(opp 'MCP servers' state)" = Scored ] || fail "high score not Scored"
[ "$(opp 'LLM API' state)" = Idea ] || fail "low score not left as Idea"
grep -q '^## Opportunities$' "$note" || fail "no Opportunities section"
section=$(sed -n '/opportunities:start/,/opportunities:end/p' "$note")
mcp=$(opp 'MCP servers' 'opp_id')
slug=$(sql "SELECT slug FROM videos WHERE opp_id = '$mcp'")
[[ $slug =~ ^[a-z0-9-]+$ ]] || fail "unsafe slug '$slug'"
grep -q "\[\[$slug\]\]" <<< "$section" || fail "shown Opportunity not linked to its file"
grep -q '(https://securitylab.example.com/mcp-injection)' <<< "$section" || fail "sources not linked"
grep -q 'MCP file servers' <<< "$section" && fail "second member of a Cluster shown"
grep -q -e 'LLM API' -e Celebrity <<< "$section" && fail "below-threshold Opportunity shown"
grep -q B_breaks <<< "$section" && fail "non-glossary pillar code shown to the Founder"
[ "$(grep -n 'MCP servers' <<< "$section" | cut -d: -f1)" -lt "$(grep -n AgentGuard <<< "$section" | cut -d: -f1)" ] || fail "not ranked by score"
[ "$(sql "SELECT count(*) FROM videos WHERE state = 'proposed'")" = 2 ] || fail "expected 2 proposed Videos"
f=$VAULT/VideoQueue/pending/$slug.md
[ -f "$f" ] || fail "no pending file for the shown Opportunity"
grep -q '^reason:' "$f" && fail "model text planted a frontmatter/reason line"
[ "$(head -1 "$f")" = --- ] || fail "pending file has no frontmatter"

# reconcile accepts the new files; both writers leave each other's section alone and rerun stably
"$repo/bin/reconcile.py" 2> "$t/rerr" || { cat "$t/rerr"; fail "reconcile failed after the pipeline"; }
[ "$(sql 'SELECT count(*) FROM attention')" = 0 ] || fail "reconcile raised Attention: $(sql 'SELECT message FROM attention')"
[ "$(sql "SELECT state FROM videos WHERE slug = '$slug'")" = proposed ] || fail "reconcile changed the proposed state"
grep -q '^- digest body$' "$note" || fail "Digest text lost"
grep -q '^## Attention$' "$note" || fail "Attention section lost"
sum1=$(md5sum < "$note"); rows1=$(sql 'SELECT count(*) FROM opportunities; SELECT count(*) FROM videos')
day 2 2026-03-10; "$repo/bin/reconcile.py" 2>/dev/null
day 2 2026-03-10
[ "$(md5sum < "$note")" = "$sum1" ] || fail "rerun changed the daily note"
[ "$(sql 'SELECT count(*) FROM opportunities; SELECT count(*) FROM videos')" = "$rows1" ] || fail "rerun added rows"

# a picked Opportunity is never reset by a rerun
mkdir -p "$VAULT/VideoQueue/approved"; mv "$f" "$VAULT/VideoQueue/approved/"
"$repo/bin/reconcile.py" 2>/dev/null
day 2 2026-03-10
[ "$(sql "SELECT state FROM videos WHERE slug = '$slug'")" = approved ] || fail "rerun reset a picked Video"
[ -f "$f" ] && fail "rerun recreated a picked Opportunity's pending file"

# --- day 3: YouTube daily cap reached -> no search, signal unknown with the reason
sql "INSERT INTO api_calls (day, api, n) VALUES ('2026-03-11', 'youtube_search', 90)"
day 3 2026-03-11
grep -q googleapis "$t/http.log" && fail "YouTube searched past the daily cap"
opp 'A Rust linter' "json_extract(demand_signals, '$.yt_top_views.source')" | grep -q 'daily cap' || fail "cap not given as the reason"
# novelty compares with Scored Opportunities only: yesterday's below-threshold lookalike doesn't count
[ "$(opp 'LLM API prices drop again this week' "json_extract(score_breakdown, '$.novelty.value')")" = 1.0 ] || fail "novelty lowered by an unscored lookalike"
[ "$(sql "SELECT n FROM api_calls WHERE day = '2026-03-10' AND api = 'youtube_search'")" = 4 ] || fail "YouTube searches not counted"
# a Cluster already shown is not proposed again, however high a new member scores
[ "$(opp 'MCP servers leak files through prompt injection' 'count(DISTINCT cluster_id)')" = 1 ] || fail "day-3 repeat not in the earlier Cluster"
[ "$(sql "SELECT min(score) > 70 FROM opportunities WHERE first_seen = '2026-03-11' AND cluster_id = '$(opp 'MCP file servers' cluster_id)'")" = 1 ] || fail "fixture: day-3 repeat should score over 70"
[ "$(sql "SELECT count(*) FROM videos v JOIN opportunities o USING (opp_id) WHERE o.cluster_id = '$(opp 'MCP file servers' cluster_id)'")" = 1 ] || fail "a shown Cluster was proposed again"
# no more than show_top a day
jq '.show_top = 1' "$repo/config/scoring.json" > "$t/top1.json"
(export SV_SCORING=$t/top1.json SV_STATE_DIR=$t/state2 VAULT=$t/vault2; mkdir -p "$SV_STATE_DIR/entries"; day 2 2026-03-10)
[ "$(sqlite3 "$t/state2/opportunities.db" "SELECT count(*) FROM videos")" = 1 ] || fail "more than show_top Opportunities proposed"

# a group/other-readable credential file stops the run before any model call
chmod 644 "$SV_CONFIG_DIR/youtube-api"; calls=$(cat "$t/calls")
"$repo/bin/feed-opportunities.sh" > /dev/null 2>&1 && fail "ran with a 644 credential file"
[ "$(cat "$t/calls")" = "$calls" ] || fail "model called despite the credential check"
echo "opportunities_test: ok"
