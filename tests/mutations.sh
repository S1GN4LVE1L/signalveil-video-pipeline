#!/usr/bin/env bash
# Every guard's mutation check (CODING_STANDARDS: every guard is mutation-checked). A new guard adds its line here.
# Run on a clean, committed tree: mutate.sh restores each file with git checkout. Exits 1 if any mutation survives.
set -uo pipefail
cd "$(dirname "$0")/.."
bad=0
m() { bash tests/mutate.sh "$@" || bad=1; }
T=tests/opportunities_test.sh F=bin/opportunities.py C=bin/competitors.py S=bin/feed-opportunities.sh I=tests/invariants_test.sh

# --- #4 Opportunities
m $I "(?<!sv-)\\bclaude" "\\bclaude" $I "gateway callers allowed"
m $F 'for attempt in (1, 2):' 'for attempt in (1,):' $T retry
m $F '.replace("<", "\\u003c")' '.replace("<", "<")' $T "feed_items escape"
m $F 're.search(re.sub(r"(?<!\\)\$$", r"\\Z", s["pattern"]), v)' 're.search(s["pattern"], v)' $T "trailing newline"
m $F 'if s.get("additionalProperties") is False:' 'if False:' $T additionalProperties
m $F 'if canonical(u) not in urls]' 'if False]' $T "url in entries"
m $F 'sorted(ids - set(entries))' 'sorted(set())' $T "entry ids"
m $F 'if c["entry_id"] not in ids]' 'if False]' $T "claim entry ids"
m $F 'return rec["format_hint"] == "skip"' 'return False' $T off-beat
m $F 'if off_beat(rec):
            continue' 'if False:
            continue' $T "off-beat no requests"
m $F 'if used and used["n"] >= cap:' 'if False:' $T "youtube cap"
m $F 'if not points:
        return None' 'if not points:
        return 0' $T "hn null"
m $F 'joined = best[0] >= CFG["same_cluster_jaccard"]' 'joined = False' $T clustering
m $F ' or row["cluster_id"] in clusters' '' $T "one per cluster"
m $F 'AND score >= ? AND NOT' 'AND score >= ? - 100 AND NOT' $T threshold
m $F 'WHERE o2.cluster_id = o.cluster_id)' 'WHERE 0)' $T "no re-propose"
m $F 're.sub(r"\s+", " ", str(text))' 'str(text)' $T "newline strip"
m $F 're.sub(r"[^a-z0-9]+", "-", rec["working_title"].lower())' 'rec["working_title"].lower()' $T slug
m $F 'if norm else None' 'if norm else 0.0' $T "unknown demand"
m $F '    except ValueError:  # bad port' '    except ImportError:  # bad port' $T "malformed URL survives"
m $F '(?:\.git)?(?:/|$)' '(?:\.git)?$' $T "github release URL"
m $F 'if room <= 0 or' 'if False or' $T "show_top cap"
m $F 'out += [f"{path} lacks {k}"' 'out += [] and [f"{path} lacks {k}"' $T required
m $F 'if "enum" in s and (isinstance(v, bool) or v not in s["enum"]):' 'if False:' $T enum
m $F 'if len(v) > s.get("maxLength", math.inf):' 'if False:' $T maxLength
m $F 'ok = isinstance(v, int) and not isinstance(v, bool)' 'ok = isinstance(v, int)' $T "integer not bool"
m $F 'continue  # every URL already stored:' 'pass  # every URL already stored:' $T "all URLs stored -> no row"
m $F '(opp_id, joined and (joined["cluster_id"] or seen[0]),' '(opp_id, None,' $T "URL join to Cluster"
m $F '+ (" AND state = '"'"'Scored'"'"'" if scored_only else "")' '+ ""' $T "novelty Scored only"
m $F '        total *= 100 / (100 - w["demand"])' '        pass' $T "rescale unknown demand"
m $F ' · {links}{seen_by}")' ' · {rec["pillar"]} · {links}{seen_by}")' $T "no pillar in note"
m $F 'json.loads(row["score_breakdown"] or "{}").get("cluster")' 'None' $T "cluster provenance kept"
m $F 'f", release claim, primary: {primary or '"'"'none'"'"'}"' '", release claim"' $T "proof provenance"
m $F 'if o != row["opp_id"] and not (c == row["cluster_id"] and seen == TODAY)]' 'if o != row["opp_id"]]' $T "novelty own cluster"

# --- #5 vidIQ demand and Competitor watch
m $F 'if provisional < v["min_score"]:' 'if False:' $T "min score gate"
m $F 'elif provisional >= v["max_score"]:' 'elif False:' $T "gate upper bound"
m $F 'elif used + v["credits_per_phrase"] > v["credits_per_day"]:' 'elif False:' $T "daily cap"
m $F 'elif balance - v["credits_per_phrase"] < v["credit_floor"]:' 'elif False:' $T "credit floor"
m $F 'if balance is None:
                reason' 'if False:
                reason' $T "fail closed balance"
m $F 'r.get("query") == phrase' 'True' $T "query match"
m $F 'min(got["top_breakout"], v["breakout_cap"])' 'got["top_breakout"]' $T "breakout cap"
m $F 'not isinstance(v, bool) and math' 'math' $T "number(): bool"
m $F 'math.isfinite(v) and v' 'v' $T "number(): non-finite"
m $F 'and v >= 0 else None' 'else None' $T "number(): negative"
m $F 'if reply and (m := re.fullmatch' 'if False and (m := re.fullmatch' $T "fence stripping"
m $F 'elif not rec["search_queries"]:' 'elif False:' $T "no search phrase"
m $F 'return {"value": None, "source": "no competitor channels watched"}' 'pass' $T "coverage null when unwatched"
m $F '    refresh_coverage(db)
' '' $T "coverage refresh"
m $F 'if covered else ""' 'if False else ""' $T "coverage in note"
m $C 'if not re.fullmatch(r"UC[A-Za-z0-9_-]{22}", channel):' 'if False:' $T "channel id check"
m $C 'if not VIDEO_ID.fullmatch(str(vid)):' 'if False:' $T "video-ID filter (store)"
m $C 'ids += [vid] if VIDEO_ID.fullmatch(str(vid)) else []' 'ids += [vid]' $T "video-ID filter (videos.list)"
m $C 'if not re.fullmatch(r"[A-Za-z0-9_-]{2,64}", playlist):' 'if False:' $T "uploads-playlist regex"
m $C 'if not re.fullmatch(r"[A-Za-z0-9_-]{1,128}", token):' 'if False:' $T "page-token regex"
m $C 'int(views) if views.isdigit() else None' 'int(views)' $T "RSS views check"
m $C '            if views.isdigit():' '            if True:' $T "videos.list views check"
m $C 'if body is None:' 'if False:' $T "RSS no answer"
m $C 'except ET.ParseError:' 'except KeyError:' $T "RSS not XML"
m $C 'for _ in range(CFG["max_pages"]):' 'for _ in range(1000):' $T max_pages
m $C 'if row["backfilled_at"] and row["backfilled_at"] > week_ago:' 'if False:' $T "weekly backfill"
m $C 'if not token:' 'if True:' $T pagination
m $S 'sv_secrets_check
' '' $T "secrets check first"
m $S ' || echo "feed-opportunities: competitor watch failed; scoring without it" >&2' '' $T "competitor watch non-fatal"
m mcp/agents/balance.input-re '^balance$' '.*' $I "balance input regex"

exit $bad
