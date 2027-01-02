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

# fake claude: the balance worker answers $FAKE_BALANCE less $FAKE_DRAIN (default 10, one phrase) per vidIQ call made so
# far, or "unknown" once a call was made if $FAKE_LOST is set; the enrich (vidIQ) worker logs its stdin to $t/vidiq.<n> and
# answers each phrase with $FAKE_VOLUME/$FAKE_COMPETITION (volume null by default, leaving
# scores as free signals made them; "INF" becomes a bare Infinity; $FAKE_FENCE wraps the reply in a ```json fence);
# the tool-less pass replies with $FAKE_REPLY, and call numbers listed in $t/garbage get prose instead of JSON
cat > "$t/bin/claude" <<EOF
#!/bin/sh
case "\$*" in
  *agents/balance.json*)
    n=\$(cat "$t/vidiq-calls" 2>/dev/null || echo 0); b=\${FAKE_BALANCE:-1000}
    if [ -n "\$FAKE_LOST" ] && [ \$n -ge 1 ]; then echo unknown
    else case \$b in *[!0-9]*) echo "\$b" ;; *) echo \$(( b - n * \${FAKE_DRAIN:-10} )) ;; esac; fi
    exit 0 ;;
  *agents/enrich.json*)
    n=\$(( \$(cat "$t/vidiq-calls" 2>/dev/null || echo 0) + 1 )); echo \$n > "$t/vidiq-calls"
    tee "$t/vidiq.\$n" | jq -R -s --argjson v "\${FAKE_VOLUME:-null}" --argjson c "\${FAKE_COMPETITION:-40}" \
      'split("\n") | map(select(. != "") | {query: (env.FAKE_QUERY // .), volume: \$v, competition: \$c})' \
      | sed 's/"INF"/Infinity/g' > "$t/vidiq-reply"
    if [ -n "\$FAKE_FENCE" ]; then echo '\`\`\`json'; cat "$t/vidiq-reply"; echo '\`\`\`'; else cat "$t/vidiq-reply"; fi
    exit 0 ;;
esac
n=\$(( \$(cat "$t/calls" 2>/dev/null || echo 0) + 1 )); echo \$n > "$t/calls"
cat > "$t/stdin.\$n"
grep -qx "\$n" "$t/garbage" 2>/dev/null && { echo "Sure! Here are today's opportunities:"; exit 0; }
cat "\$FAKE_REPLY"
EOF
# fake curl: reads its -K config from stdin, logs the URL, answers listed URLs; anything else is logged as unlisted.
# $FAKE_RSS_VIEWS replaces every view count in the Competitor RSS feed
cat > "$t/bin/curl" <<EOF
#!/bin/sh
url=\$(sed -n 's/^url = "\(.*\)"\$/\1/p'); echo "\$url" >> "$t/http.log"
case "\$url" in
  *hn.algolia.com*securitylab.example.com*) echo '{"hits":[{"points":250},{"points":3}]}' ;;
  *hn.algolia.com*cve.example.org*|*hn.algolia.com*minor*) echo '{"hits":[]}' ;;
  *hn.algolia.com*news.example.org*) echo '{"hits":[{"points":120}]}' ;;
  *hn.algolia.com*github.com*acme*) echo '{"hits":[{"points":40}]}' ;;
  *hn.algolia.com*aiweekly.example.com*) exit 22 ;;
  *hn.algolia.com*) echo '{"hits":[{"points":0}]}' ;;
  https://www.youtube.com/feeds/videos.xml?channel_id=UCcompetitor0000000000aa)
    if [ -n "\$FAKE_RSS_VIEWS" ]; then sed "s/views=\"[0-9]*\"/views=\"\$FAKE_RSS_VIEWS\"/" "$fx/competitor-rss.xml"; else cat "$fx/competitor-rss.xml"; fi ;;
  https://www.googleapis.com/youtube/v3/channels?part=contentDetails\&id=UCcompetitor0000000000aa\&key=test-key)
    echo '{"items":[{"contentDetails":{"relatedPlaylists":{"uploads":"UUcompetitorUploads0001"}}}]}' ;;
  https://www.googleapis.com/youtube/v3/playlistItems?part=snippet\&maxResults=50\&playlistId=UUcompetitorUploads0001\&key=test-key)
    echo '{"nextPageToken":"PAGE2tok","items":[{"snippet":{"title":"Old talk one","publishedAt":"2025-01-02T10:00:00Z","resourceId":{"videoId":"cmpOLD00001"}}}]}' ;;
  https://www.googleapis.com/youtube/v3/playlistItems?part=snippet\&maxResults=50\&playlistId=UUcompetitorUploads0001\&pageToken=PAGE2tok\&key=test-key)
    echo '{"items":[{"snippet":{"title":"Old talk two","publishedAt":"2025-01-01T10:00:00Z","resourceId":{"videoId":"cmpOLD00002"}}},{"snippet":{"title":"Evil","resourceId":{"videoId":"../evil0000"}}}]}' ;;
  https://www.googleapis.com/youtube/v3/videos?part=contentDetails,statistics\&id=cmpOLD00001,cmpOLD00002\&key=test-key)
    echo '{"items":[{"id":"cmpOLD00001","statistics":{"viewCount":"-5"},"contentDetails":{"duration":"PT45S"}},{"id":"cmpOLD00002","statistics":{"viewCount":"800"},"contentDetails":{"duration":"PT50S"}}]}' ;;
  https://www.googleapis.com/youtube/v3/videos?part=contentDetails,statistics\&id=cmpNEW00001,cmpNEW00002,cmpNEW00003,cmpNEW00004,cmpNEW00005,cmpNEW00006\&key=test-key)
    printf '{"items":[%s]}\n' '{"id":"cmpNEW00001","contentDetails":{"duration":"PT30S"}},{"id":"cmpNEW00002","contentDetails":{"duration":"PT40S"}},{"id":"cmpNEW00003","contentDetails":{"duration":"PT1M"}},{"id":"cmpNEW00004","contentDetails":{"duration":"PT50S"}},{"id":"cmpNEW00005","contentDetails":{"duration":"PT20M5S"}},{"id":"cmpNEW00006","contentDetails":{"duration":"PT0S"}}' ;;
  https://www.googleapis.com/youtube/v3/videos?part=contentDetails,statistics\&id=cmpNEW00001,cmpNEW00002,cmpNEW00003,cmpNEW00004,cmpNEW00005,cmpNEW00006,cmpOLD00001\&key=test-key)
    echo '{"items":[{"id":"cmpNEW00001","contentDetails":{"duration":"PT30S"}},{"id":"cmpNEW00003","contentDetails":{"duration":"PT1M"}},{"id":"cmpOLD00001","contentDetails":{"duration":"PT45S"}}]}' ;;
  https://www.googleapis.com/youtube/v3/videos?part=contentDetails,statistics\&id=cmpCCC00001\&key=test-key) echo '{"items":[]}' ;;
  https://www.youtube.com/feeds/videos.xml?channel_id=UCcompetitor0000000000dd) exit 22 ;;
  https://www.googleapis.com/youtube/v3/channels?part=contentDetails\&id=UCcompetitor0000000000dd\&key=test-key)
    echo '{"items":[{"contentDetails":{"relatedPlaylists":{"uploads":"UUdd0000000001"}}}]}' ;;
  https://www.googleapis.com/youtube/v3/playlistItems?part=snippet\&maxResults=50\&playlistId=UUdd0000000001\&key=test-key) exit 22 ;;
  https://www.youtube.com/feeds/videos.xml?channel_id=UCcompetitor0000000000bb) exit 22 ;;
  https://www.googleapis.com/youtube/v3/channels?part=contentDetails\&id=UCcompetitor0000000000bb\&key=test-key)
    echo '{"items":[{"contentDetails":{"relatedPlaylists":{"uploads":"bad/playlist"}}}]}' ;;
  https://www.youtube.com/feeds/videos.xml?channel_id=UCcompetitor0000000000cc) echo 'not xml <' ;;
  https://www.googleapis.com/youtube/v3/channels?part=contentDetails\&id=UCcompetitor0000000000cc\&key=test-key)
    echo '{"items":[{"contentDetails":{"relatedPlaylists":{"uploads":"UUcc0000000001"}}}]}' ;;
  https://www.googleapis.com/youtube/v3/playlistItems?part=snippet\&maxResults=50\&playlistId=UUcc0000000001\&key=test-key)
    echo '{"nextPageToken":"bad&token","items":[{"snippet":{"title":"CC talk","publishedAt":"2025-02-01T10:00:00Z","resourceId":{"videoId":"cmpCCC00001"}}}]}' ;;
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
[ "$(sql 'SELECT count(*) FROM opportunities')" = 9 ] || fail "expected 9 Opportunities after day 2, got $(sql 'SELECT count(*) FROM opportunities')"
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
[ "$(sql "SELECT json_type(demand_signals, '$.hn_points.value') || json_extract(demand_signals, '$.hn_points.source') FROM opportunities WHERE record LIKE '%Two-source minor%' LIMIT 1")" = "nullhn.algolia.com: no story links a source URL" ] || fail "a story never posted to Hacker News not left unknown"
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
grep -q -e 'LLM API' -e Celebrity -e 'Two-source minor' <<< "$section" && fail "below-threshold Opportunity shown"
[ "$(opp 'Two-source minor' "score < 70 AND json_extract(score_breakdown, '$.proof.value') = 1")" = 1 ] || fail "fixture: Two-source minor should be below 70 on 2 domains"
grep -q B_breaks <<< "$section" && fail "non-glossary pillar code shown to the Founder"
[ "$(grep -n 'MCP servers' <<< "$section" | cut -d: -f1)" -lt "$(grep -n AgentGuard <<< "$section" | cut -d: -f1)" ] || fail "not ranked by score"
[ "$(sql "SELECT count(*) FROM videos WHERE state = 'proposed'")" = 2 ] || fail "expected 2 proposed Videos"
# #35: Gate 1 Holds a Script whose sources span fewer than 2 domains, so such an Opportunity is not shown, however high it scores
[ "$(opp 'Single-source' 'score >= 70')" = 1 ] || fail "fixture: Single-source should score 70 or more"
grep -q 'Single-source' <<< "$section" && fail "an Opportunity on one source domain was shown"
[ "$(sql "SELECT count(*) FROM videos JOIN opportunities USING (opp_id) WHERE json_extract(score_breakdown, '$.proof.value') IS NOT 1")" = 0 ] \
  || fail "a shown Opportunity would be Held at Gate 1"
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
[ "$(sql "SELECT n FROM api_calls WHERE day = '2026-03-10' AND api = 'youtube_search'")" = 6 ] || fail "YouTube searches not counted"
# a Cluster already shown is not proposed again, however high a new member scores
[ "$(opp 'MCP servers leak files through prompt injection' 'count(DISTINCT cluster_id)')" = 1 ] || fail "day-3 repeat not in the earlier Cluster"
[ "$(sql "SELECT min(score) > 70 FROM opportunities WHERE first_seen = '2026-03-11' AND cluster_id = '$(opp 'MCP file servers' cluster_id)'")" = 1 ] || fail "fixture: day-3 repeat should score over 70"
[ "$(sql "SELECT count(*) FROM videos v JOIN opportunities o USING (opp_id) WHERE o.cluster_id = '$(opp 'MCP file servers' cluster_id)'")" = 1 ] || fail "a shown Cluster was proposed again"
# no more than show_top a day
jq '.show_top = 1' "$repo/config/scoring.json" > "$t/top1.json"
(export SV_SCORING=$t/top1.json SV_STATE_DIR=$t/state2 VAULT=$t/vault2; mkdir -p "$SV_STATE_DIR/entries"; day 2 2026-03-10)
[ "$(sqlite3 "$t/state2/opportunities.db" "SELECT count(*) FROM videos")" = 1 ] || fail "more than show_top Opportunities proposed"

[ "$(opp 'A Rust linter' "json_type(demand_signals, '$.competitor_coverage.value')")" = null ] || fail "coverage not unknown (null) before any channel was watched"

# --- day 4: vidIQ only near the threshold, within the daily cap and above the credit floor; competitor watch
printf 'UCcompetitor0000000000aa\nnot-a-channel\nUCcompetitor0000000000bb\nUCcompetitor0000000000cc\nUCcompetitor0000000000dd\n' > "$SV_CONFIG_DIR/competitors.txt"; chmod 600 "$SV_CONFIG_DIR/competitors.txt"
rm -f "$t/vidiq-calls" "$t/vidiq".*
FAKE_VOLUME=20000 FAKE_COMPETITION=true FAKE_FENCE=1 day 4 2026-03-12
[ -s "$t/unlisted" ] && fail "unexpected HTTP requests: $(cat "$t/unlisted")"
[ "$(cat "$t/vidiq-calls")" = 2 ] || fail "expected one vidIQ call per near-threshold Opportunity, got $(cat "$t/vidiq-calls")"
# vidIQ input is exactly the record's validated search phrase: no title, claim or feed text
[ "$(cat "$t/vidiq.1")" = 'passkeys for developers' ] || fail "vidIQ input was not just the search phrase: $(cat "$t/vidiq.1")"
[ "$(cat "$t/vidiq.2")" = 'local llm runner' ] || fail "second vidIQ input wrong: $(cat "$t/vidiq.2")"
grep -q 'keyboard' "$t"/vidiq.* && fail "an Opportunity far below the threshold got a vidIQ call"
opp 'A mechanical keyboard' "json_extract(demand_signals, '$.vidiq_volume.source')" | grep -q 'below' || fail "no reason for skipping vidIQ"
[ "$(opp 'A mechanical keyboard' "json_type(demand_signals, '$.vidiq_volume.value')")" = null ] || fail "skipped vidIQ signal not null"
[ "$(opp 'Passkeys' "json_extract(demand_signals, '$.vidiq_volume.value')")" = 20000 ] || fail "vidIQ volume not stored"
[ "$(opp 'Passkeys' "json_type(demand_signals, '$.vidiq_breakout')")" = "" ] || fail "vidIQ's breakout score still stored"
[ "$(opp 'Passkeys' "json_type(demand_signals, '$.vidiq_volume.competition')")" = null ] || fail "a boolean vidIQ value was kept"
grep -q 'coding agent hijack' "$t"/vidiq.* && fail "an Opportunity already over the gate's upper bound got a vidIQ call"
opp 'Prompt injection hijacks' "json_extract(demand_signals, '$.vidiq_volume.source')" | grep -q 'already 80' || fail "no reason for skipping vidIQ above the bound"
opp 'Rotating API keys' "json_extract(demand_signals, '$.vidiq_volume.source')" | grep -q 'no search phrase' || fail "Opportunity without a search phrase not explained"
opp 'Passkeys' "json_extract(score_breakdown, '$.demand.from')" | grep -q vidIQ || fail "score does not name vidIQ as a source"
[ "$(opp 'Passkeys' state)" = Scored ] || fail "vidIQ demand did not lift the near-threshold Opportunity to Scored ($(opp 'Passkeys' score))"
[ "$(sql "SELECT n FROM api_calls WHERE day = '2026-03-12' AND api = 'vidiq_credits'")" = 20 ] || fail "vidIQ credits not counted"
# competitor watch: a new upload from the RSS feed is stored and marks the story it covers; the bad channel line is skipped
[ "$(sql "SELECT title FROM competitor_videos WHERE video_id = 'cmpNEW00001'")" = 'Passkeys replace passwords in developer tools: what changes' ] || fail "new Competitor video not stored"
[ "$(sql "SELECT group_concat(video_id) FROM (SELECT video_id FROM competitor_videos ORDER BY video_id)")" = cmpCCC00001,cmpNEW00001,cmpNEW00002,cmpNEW00003,cmpNEW00004,cmpNEW00005,cmpNEW00006,cmpOLD00001,cmpOLD00002 ] \
  || fail "Competitor videos wrong (malformed IDs must be dropped): $(sql 'SELECT group_concat(video_id) FROM competitor_videos')"
[ "$(sql "SELECT views FROM competitor_videos WHERE video_id = 'cmpOLD00002'")" = 800 ] || fail "backfill views not stored"
[ "$(sql "SELECT views FROM competitor_videos WHERE video_id = 'cmpOLD00001'")" = 1300 ] || fail "a negative view count replaced the RSS views"
[ "$(sql "SELECT typeof(views) FROM competitor_videos WHERE video_id = 'cmpNEW00002'")" = null ] || fail "non-numeric RSS views stored"
grep -q 'evil' "$t/http.log" && fail "a malformed video ID reached videos.list"
grep -q 'bb: RSS feed did not answer' "$t/err" || fail "silent RSS failure"
grep -q 'cc: RSS feed is not XML' "$t/err" || fail "non-XML RSS not logged"
grep -q 'bad/playlist' "$t/http.log" && fail "a malformed uploads playlist reached a URL"
grep -q 'bb: no uploads playlist' "$t/err" || fail "malformed uploads playlist not logged"
grep -q 'bad&token' "$t/http.log" && fail "a malformed page token reached a URL"
grep -q 'cc: odd page token' "$t/err" || fail "malformed page token not logged"
grep -q 'not-a-channel' "$t/http.log" && fail "invalid channel ID reached a URL"
grep -q 'not-a-channel' "$t/err" || fail "invalid channel ID not logged"
[ "$(sql "SELECT n FROM api_calls WHERE day = '2026-03-12' AND api = 'youtube_units'")" = 11 ] || fail "Data API units not counted (aa 5, bb 1, cc 3, dd 2): $(sql "SELECT n FROM api_calls WHERE day = '2026-03-12' AND api = 'youtube_units'")"
[ "$(opp 'Passkeys' "json_extract(demand_signals, '$.competitor_coverage.value[0]')")" = cmpNEW00001 ] || fail "covered-by-competitor signal not set"
[ "$(opp 'Prompt injection hijacks' "json_extract(demand_signals, '$.competitor_coverage.value')")" = '[]' ] || fail "uncovered story not marked uncovered"
# coverage is refreshed on earlier Opportunities and shown in the note
sql "SELECT json_extract(demand_signals, '$.competitor_coverage.value') FROM opportunities WHERE first_seen = '2026-03-10' AND record LIKE '%MCP servers leak files through%'" \
  | grep -q cmpNEW00003 || fail "a later Competitor video did not mark an earlier Opportunity"
# ...but its Breakout stays the one it was scored with (none then): the stored signal is the score's input
[ "$(sql "SELECT json_type(demand_signals, '$.breakout.value') FROM opportunities WHERE first_seen = '2026-03-10' AND record LIKE '%MCP servers leak files through%'")" = null ] \
  || fail "Breakout of an already scored Opportunity changed"
grep 'Passkeys replace' "$VAULT/Feeds/2026-03-12.md" | grep -q 'Competitor coverage: 2 Competitor videos$' || fail "Competitor coverage not shown in the daily note"
grep 'Prompt injection hijacks' "$VAULT/Feeds/2026-03-12.md" | grep -q 'Competitor coverage' && fail "Competitor coverage shown for an uncovered story"
# Competitor coverage: word-bigram Jaccard of video title and working title >= competitors.coverage_jaccard (0.4)
# ('MCP file servers ...' vs 'MCP servers leak files through prompts': 0.33)
[ "$(opp 'MCP file servers' "json_extract(demand_signals, '$.competitor_coverage.value')")" = '[]' ] || fail "coverage matched below its threshold"
# Breakout baseline: each Competitor's median views over its Shorts (<= 60 s) with known views (9230, 1300, 900, 800, 50000);
# the 20-minute video (900000), the live stream (0 s, 100000) and the Short without views are left out
[ "$(sql "SELECT median_views || '|' || median_source FROM competitor_channels WHERE channel_id = 'UCcompetitor0000000000aa'")" = '1300.0|median views of 5 Competitor Shorts, 2026-03-12' ] \
  || fail "Breakout baseline not stored with its source: $(sql "SELECT median_views, median_source FROM competitor_channels")"
[ "$(sql "SELECT duration_s FROM competitor_videos WHERE video_id = 'cmpNEW00005'")" = 1205 ] || fail "duration not stored in seconds"
[ "$(sql "SELECT typeof(median_views) || '|' || median_source FROM competitor_channels WHERE channel_id = 'UCcompetitor0000000000cc'")" = 'null|no Competitor Shorts with known views, 2026-03-12' ] \
  || fail "a Competitor without view counts got a baseline"
# Breakout of an Opportunity: highest views / median among its covering Competitor videos, capped 10x; null with a reason without coverage
[ "$(opp 'Passkeys' "json_extract(demand_signals, '$.breakout.value')")" = 7.1 ] || fail "Breakout not views / median of a Short (9230 / 1300; the long video is left out)"
opp 'Passkeys' "json_extract(demand_signals, '$.breakout.source')" | grep -q cmpNEW00001 || fail "Breakout does not name its Competitor video"
[ "$(opp 'A mechanical keyboard' "json_extract(demand_signals, '$.breakout.value')")" = 10 ] || fail "Breakout not capped at 10x (50000 / 1300)"
[ "$(opp 'Prompt injection hijacks' "json_type(demand_signals, '$.breakout.value')")" = null ] || fail "Breakout without coverage not null"
opp 'Prompt injection hijacks' "json_extract(demand_signals, '$.breakout.source')" | grep -q 'no Competitor coverage' || fail "Breakout without coverage not explained"
# covered only by a Short without known views: unknown, not a crash
[ "$(opp 'Comparing local' "json_extract(demand_signals, '$.competitor_coverage.value[0]')")" = cmpNEW00002 ] || fail "fixture: Comparing local should be covered by cmpNEW00002"
opp 'Comparing local' "json_extract(demand_signals, '$.breakout.source')" | grep -q 'no Breakout baseline' || fail "Breakout of a covering Short without views not unknown"
opp 'Passkeys' "json_extract(score_breakdown, '$.demand.from')" | grep -q 'Breakout' || fail "score does not use Breakout"
# a complete upload history raises no Attention; one cut off by an odd page token or an unanswered playlistItems.list does
[ "$(sql "SELECT count(*) FROM attention WHERE slug IN ('competitor-UCcompetitor0000000000aa', 'competitor-UCcompetitor0000000000bb')")" = 0 ] \
  || fail "complete history raised Attention: $(sql 'SELECT slug, message FROM attention')"
sql "SELECT message FROM attention WHERE slug = 'competitor-UCcompetitor0000000000cc' AND resolved_at IS NULL" | grep -q 'odd page token' || fail "odd page token raised no Attention"
sql "SELECT message FROM attention WHERE slug = 'competitor-UCcompetitor0000000000dd' AND resolved_at IS NULL" | grep -q 'did not answer' || fail "unanswered playlistItems.list raised no Attention"
# Competitor video titles never reach a tool-holding worker (spec story 55): no stored title is in any vidIQ input
sql "SELECT title FROM competitor_videos" | while IFS= read -r title; do
  if grep -qiF -- "$title" "$t"/vidiq.*; then fail "Competitor video title reached a tool-holding worker: $title"; fi
done
day 4 2026-03-12
grep -qE 'UCcompetitor0000000000aa&key|UUcompetitorUploads0001' "$t/http.log" && fail "upload history fetched again the same week"
grep -q 'feeds/videos.xml' "$t/http.log" || fail "RSS not checked on the daily run"
[ "$(cat "$t/vidiq-calls")" = 2 ] || fail "a rerun called vidIQ again"
# a duration videos.list did not answer (cmpCCC00001) is asked again only after backfill_days, not on every run
grep -q 'id=cmpCCC00001' "$t/http.log" && fail "an unanswered duration was asked again the same day"
: > "$t/http.log"; SV_TODAY=2026-03-13 "$repo/bin/competitors.py" 2>/dev/null
grep -q 'id=cmpCCC00001' "$t/http.log" && fail "an unanswered duration was asked again the next day"
: > "$t/http.log"; SV_TODAY=2026-03-19 "$repo/bin/competitors.py" 2>/dev/null
grep -q 'id=cmpCCC00001' "$t/http.log" || fail "an unanswered duration was not asked again after backfill_days"
grep -q 'id=cmpNEW00001' "$t/http.log" && fail "a known duration was asked again"
[ -s "$t/unlisted" ] && fail "unexpected HTTP requests: $(cat "$t/unlisted")"
# the credit floor (300) stops calls on the balance actually left, estimating the next call at the largest charge seen:
# 335 less a 20-credit call is 315, too little for another 20 (estimating 10 would allow it and overshoot to 295)
(export SV_STATE_DIR=$t/state3 VAULT=$t/vault3 FAKE_BALANCE=335 FAKE_DRAIN=20 FAKE_VOLUME='"INF"' FAKE_COMPETITION=-3; mkdir -p "$SV_STATE_DIR/entries"; rm -f "$t/vidiq-calls"; day 4 2026-03-12)
[ "$(cat "$t/vidiq-calls")" = 1 ] || fail "vidIQ called below the credit floor"
sqlite3 "$t/state3/opportunities.db" "SELECT json_extract(demand_signals, '$.vidiq_volume.source') FROM opportunities" | grep -q 'floor' || fail "floor not given as the reason"
[ "$(sqlite3 "$t/state3/opportunities.db" "SELECT n FROM api_calls WHERE api = 'vidiq_credits'")" = 20 ] || fail "ledger does not hold the credits actually charged"
[ "$(sqlite3 "$t/state3/opportunities.db" "SELECT json_type(demand_signals, '$.vidiq_volume.value') || json_type(demand_signals, '$.vidiq_volume.competition') FROM opportunities WHERE record LIKE '%Passkeys replace%'")" = nullnull ] \
  || fail "an infinite or negative vidIQ value was kept"
# a negative balance reply fails closed too
(export SV_STATE_DIR=$t/state9 VAULT=$t/vault9 FAKE_BALANCE=-5; mkdir -p "$SV_STATE_DIR/entries"; rm -f "$t/vidiq-calls"; day 4 2026-03-12)
[ -e "$t/vidiq-calls" ] && fail "vidIQ called with a negative balance reply"
sqlite3 "$t/state9/opportunities.db" "SELECT json_extract(demand_signals, '$.vidiq_volume.source') FROM opportunities" | grep -q 'balance unknown' || fail "negative balance not read as unknown"
# an unreadable balance fails closed
(export SV_STATE_DIR=$t/state4 VAULT=$t/vault4 FAKE_BALANCE='plenty'; mkdir -p "$SV_STATE_DIR/entries"; rm -f "$t/vidiq-calls"; day 4 2026-03-12)
[ -e "$t/vidiq-calls" ] && fail "vidIQ called without a readable balance"
[ "$(sqlite3 "$t/state4/opportunities.db" "SELECT state FROM opportunities WHERE record LIKE '%Passkeys replace%'")" = Idea ] || fail "fixture: Passkeys should need vidIQ to reach 70"
# the daily cap stops calls on credits actually charged, estimating the next call at the largest charge seen: a 25-credit
# call leaves 15 of 40, too few for another 25 (estimating 10 would allow it and overshoot to 50)
jq '.vidiq.credits_per_day = 40 | .competitors.max_pages = 1' "$repo/config/scoring.json" > "$t/cap40.json"
(export SV_SCORING=$t/cap40.json SV_STATE_DIR=$t/state5 VAULT=$t/vault5 FAKE_VOLUME=20000 FAKE_QUERY='some other phrase' FAKE_DRAIN=25 FAKE_RSS_VIEWS=0; mkdir -p "$SV_STATE_DIR/entries"; rm -f "$t/vidiq-calls"; day 4 2026-03-12)
[ "$(cat "$t/vidiq-calls")" = 1 ] || fail "vidIQ called past the daily cap"
[ "$(sqlite3 "$t/state5/opportunities.db" "SELECT n FROM api_calls WHERE api = 'vidiq_credits'")" = 25 ] || fail "ledger not corrected to the 25 credits charged"
[ "$(sqlite3 "$t/state5/opportunities.db" "SELECT median_views FROM competitor_channels WHERE channel_id = 'UCcompetitor0000000000aa'")" = 0.0 ] || fail "fixture: state5 baseline should be 0"
# every view count 0: no Breakout baseline, so a covered Opportunity's Breakout is unknown, not a division by zero
sqlite3 "$t/state5/opportunities.db" "SELECT json_extract(demand_signals, '$.breakout.source') FROM opportunities WHERE record LIKE '%Passkeys replace%'" | grep -q 'no Breakout baseline' \
  || fail "Breakout with a zero baseline not unknown"
sqlite3 "$t/state5/opportunities.db" "SELECT json_extract(demand_signals, '$.vidiq_volume.source') FROM opportunities" | grep -q 'daily cap' || fail "cap not given as the reason"
[ "$(sqlite3 "$t/state5/opportunities.db" "SELECT json_type(demand_signals, '$.vidiq_volume.value') FROM opportunities WHERE record LIKE '%Passkeys replace%'")" = null ] || fail "a vidIQ answer for another phrase was used"
grep -q PAGE2tok "$t/http.log" && fail "backfill read past max_pages"
# a history cut off at max_pages raises Attention for that Competitor; a later complete backfill resolves it
a5() { sqlite3 "$t/state5/opportunities.db" "SELECT message FROM attention WHERE slug = 'competitor-UCcompetitor0000000000aa' AND resolved_at IS NULL"; }
a5 | grep -q 'stopped at 50 Competitor videos' || fail "truncated history raised no Attention"
[ "$(sqlite3 "$t/state5/opportunities.db" "SELECT count(*) FROM attention WHERE slug = 'competitor-UCcompetitor0000000000bb'")" = 0 ] || fail "Attention raised for a Competitor without any history read"
SV_STATE_DIR=$t/state5 SV_TODAY=2026-03-20 "$repo/bin/competitors.py" 2>/dev/null
[ -z "$(a5)" ] || fail "complete backfill did not resolve the truncated-history Attention"
# an unreadable balance after a call keeps the reservation and stops further calls
(export SV_STATE_DIR=$t/state7 VAULT=$t/vault7 FAKE_LOST=1; mkdir -p "$SV_STATE_DIR/entries"; rm -f "$t/vidiq-calls"; day 4 2026-03-12)
[ "$(cat "$t/vidiq-calls")" = 1 ] || fail "vidIQ called again after the balance became unreadable"
[ "$(sqlite3 "$t/state7/opportunities.db" "SELECT n FROM api_calls WHERE api = 'vidiq_credits'")" = 10 ] || fail "reservation not kept when the balance became unreadable"
sqlite3 "$t/state7/opportunities.db" "SELECT json_extract(demand_signals, '$.vidiq_volume.source') FROM opportunities" | grep -q 'balance unknown' || fail "unknown balance not given as the reason"
# a balance that rose during a call (a top-up) counts as 0 credits spent, never a negative charge
(export SV_STATE_DIR=$t/state8 VAULT=$t/vault8 FAKE_DRAIN=-5; mkdir -p "$SV_STATE_DIR/entries"; rm -f "$t/vidiq-calls"; day 4 2026-03-12)
[ "$(sqlite3 "$t/state8/opportunities.db" "SELECT n FROM api_calls WHERE api = 'vidiq_credits'")" = 0 ] || fail "a rising balance was booked as negative credits"
# a failing competitor watch doesn't stop scoring
mkdir -m 700 "$t/cfg6" "$t/cfg6/competitors.txt"; cp -p "$SV_CONFIG_DIR/youtube-api" "$t/cfg6/"
(export SV_CONFIG_DIR=$t/cfg6 SV_STATE_DIR=$t/state6 VAULT=$t/vault6; mkdir -p "$SV_STATE_DIR/entries"; day 4 2026-03-12)
grep -q 'competitor watch failed' "$t/err" || fail "competitor watch failure not reported"
[ "$(sqlite3 "$t/state6/opportunities.db" "SELECT count(*) FROM opportunities WHERE score IS NOT NULL")" -gt 0 ] || fail "scoring skipped after a competitor watch failure"

# --- #40: a story on one domain yesterday and on another today is shown today, citing both
(export SV_STATE_DIR=$t/state10 VAULT=$t/vault10; mkdir -p "$SV_STATE_DIR/entries"
 day 5 2026-04-01
 [ "$(opp 'Agent SDK leaks' 'score >= 70')" = 1 ] || fail "fixture: the day-5 story should score 70 or more"
 [ "$(sql 'SELECT count(*) FROM videos')" = 0 ] || fail "a story on one domain was shown"
 day 6 2026-04-02
 o=$(sql "SELECT opp_id FROM opportunities WHERE first_seen = '2026-04-02'")
 [ "$(sql 'SELECT count(DISTINCT cluster_id) FROM opportunities')" = 1 ] || fail "fixture: both days should be one Cluster"
 [ "$(sql "SELECT json_extract(score_breakdown, '$.proof.value') FROM opportunities WHERE opp_id = '$o'")" = 1 ] || fail "the Cluster's sources not counted in proof"
 [ "$(sql "SELECT json_extract(score_breakdown, '$.novelty.value') FROM opportunities WHERE opp_id = '$o'")" = 1.0 ] || fail "novelty lowered by an unshown member of its own Cluster"
 slug=$(sql "SELECT slug FROM videos WHERE opp_id = '$o'"); [ -n "$slug" ] || fail "a story on 2 domains over 2 days not shown"
 { grep -q alphawire "$VAULT/VideoQueue/pending/$slug.md" && grep -q betadesk "$VAULT/VideoQueue/pending/$slug.md"; } || fail "pending file does not list the Cluster's sources"
 grep -q alphawire "$VAULT/Feeds/2026-04-02.md" || fail "the note does not link the Cluster's sources") || exit 1

# a group/other-readable credential file stops the run before any model call
chmod 644 "$SV_CONFIG_DIR/youtube-api"; calls=$(cat "$t/calls"); : > "$t/http.log"
"$repo/bin/feed-opportunities.sh" > /dev/null 2>&1 && fail "ran with a 644 credential file"
[ "$(cat "$t/calls")" = "$calls" ] || fail "model called despite the credential check"
[ -s "$t/http.log" ] && fail "HTTP requests made despite the credential check"
echo "opportunities_test: ok"
