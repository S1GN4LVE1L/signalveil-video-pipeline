#!/usr/bin/env bash
# Every guard's mutation check (CODING_STANDARDS: every guard is mutation-checked). A new guard adds its line here.
# Runs on HEAD in its own worktree (uncommitted changes are not tested). Exits 1 if any mutation survives.
set -uo pipefail
cd "$(dirname "$0")/.."
if [ -z "${SV_MUTATION_TREE:-}" ]; then  # mutate in a throwaway worktree at HEAD, so the working tree is never edited
  tree=$(mktemp -d) && git worktree add -q --detach "$tree" HEAD || exit 2
  [ ! -d video/node_modules ] || ln -s "$PWD/video/node_modules" "$tree/video/node_modules"
  SV_MUTATION_TREE=1 bash "$tree/tests/mutations.sh"; code=$?
  git worktree remove --force "$tree"
  exit $code
fi
bad=0
m() { bash tests/mutate.sh "$@" || bad=1; }
T=tests/opportunities_test.sh F=bin/opportunities.py C=bin/competitors.py S=bin/feed-opportunities.sh I=tests/invariants_test.sh R=bin/reconcile.py RT=tests/reconcile_test.sh L=lib/svdb.py SC=bin/scripts.py ST=tests/scripts_test.sh V=bin/voice.py VT=tests/voice_test.sh A=lib/approved.py
P=bin/shots.py PT=tests/shots_test.sh SL=lib/shotlist.py K=bin/check.py KT=tests/check_test.sh X=bin/assemble.py XT=tests/assemble_test.sh

# --- #4 Opportunities
m $I "(?<!sv-)\\bclaude" "\\bclaude" $I "gateway callers allowed"
m $F 'for attempt in (1, 2):' 'for attempt in (1,):' $T retry
m $F '.replace("<", "\\u003c")' '.replace("<", "<")' $T "feed_items escape"
m $L 're.search(re.sub(r"(?<!\\)\$$", r"\\Z", s["pattern"]), v)' 're.search(s["pattern"], v)' $T "trailing newline"
m $L 'if s.get("additionalProperties") is False:' 'if False:' $T additionalProperties
m $F 'if canonical(u) not in urls]' 'if False]' $T "url in entries"
m $F 'sorted(ids - set(entries))' 'sorted(set())' $T "entry ids"
m $F 'if c["entry_id"] not in ids]' 'if False]' $T "claim entry ids"
m $F 'return rec["format_hint"] == "skip"' 'return False' $T off-beat
m $F 'if off_beat(rec):
            continue' 'if False:
            continue' $T "off-beat no requests"
m $F 'if used and used["n"] >= cap:' 'if False:' $T "youtube cap"
m $F 'if not answered:
        return None' 'if not answered:
        return 0' $T "hn null"
m $F 'if not points:  # never posted there says nothing about demand, unlike a post nobody voted for
        return None' 'if not points:
        return 0' $T "hn: a story never posted there is unknown, not 0"
m $F 'joined = best[0] >= CFG["same_cluster_jaccard"]' 'joined = False' $T clustering
m $F ' or row["cluster_id"] in clusters' '' $T "one per cluster"
m $F 'first_seen = ? AND score >= ?' 'first_seen = ? AND score >= ? - 100' $T threshold
m $F 'WHERE o2.cluster_id = o.cluster_id)' 'WHERE 0)' $T "no re-propose"
m $L 're.sub(r"\s+", " ", str(text))' 'str(text)' $T "newline strip"
m $F 're.sub(r"[^a-z0-9]+", "-", rec["working_title"].lower())' 'rec["working_title"].lower()' $T slug
m $F 'if norm else None' 'if norm else 0.0' $T "unknown demand"
m $L '    except ValueError:  # bad port' '    except ImportError:  # bad port' $T "malformed URL survives"
m $F '(?:\.git)?(?:/|$)' '(?:\.git)?$' $T "github release URL"
m $F 'if room <= 0 or' 'if False or' $T "show_top cap"
m $L 'out += [f"{path} lacks {k}"' 'out += [] and [f"{path} lacks {k}"' $T required
m $L 'if "enum" in s and (isinstance(v, bool) or v not in s["enum"]):' 'if False:' $T enum
m $L 'if len(v) > s.get("maxLength", math.inf):' 'if False:' $T maxLength
m $L 'ok = isinstance(v, int) and not isinstance(v, bool)' 'ok = isinstance(v, int)' $T "integer not bool"
m $F 'continue  # every URL already stored:' 'pass  # every URL already stored:' $T "all URLs stored -> no row"
m $F '(opp_id, joined and (joined["cluster_id"] or seen[0]),' '(opp_id, None,' $T "URL join to Cluster"
m $F '+ (" AND state = '"'"'Scored'"'"'" if scored_only else "")' '+ ""' $T "novelty Scored only"
m $F '        total *= 100 / (100 - w["demand"])' '        pass' $T "rescale unknown demand"
m $F ' · {links}{seen_by}")' ' · {rec["pillar"]} · {links}{seen_by}")' $T "no pillar in note"
m $F 'json.loads(row["score_breakdown"] or "{}").get("cluster")' 'None' $T "cluster provenance kept"
m $F 'f", release claim, primary: {primary or '"'"'none'"'"'}"' '", release claim"' $T "proof provenance"
m $F 'if o != row["opp_id"] and c != row["cluster_id"]]' 'if o != row["opp_id"]]' $T "novelty own cluster"
m $F "proof.value') = 1 AND NOT" "proof.value') >= 0 AND NOT" $T "#35: an Opportunity on one source domain is not shown"
m $F 'and bool(primary or not' 'and (primary or not' $T "proof: a release on 2+ domains with a primary source scores"

# --- #5 vidIQ demand and Competitor watch
m $F 'if provisional < v["min_score"]:' 'if False:' $T "min score gate"
m $F 'elif provisional >= v["max_score"]:' 'elif False:' $T "gate upper bound"
m $F 'if balance is None:
                reason' 'if False:
                reason' $T "fail closed balance"
m $F 'r.get("query") == phrase' 'True' $T "query match"
m $F 'not isinstance(v, bool) and math' 'math' $T "number(): bool"
m $F 'math.isfinite(v) and v' 'v' $T "number(): non-finite"
m $F 'and v >= 0 else None' 'else None' $T "number(): negative"
m $F 'if reply and (m := re.fullmatch' 'if False and (m := re.fullmatch' $T "fence stripping"
m $F 'elif not rec["search_queries"]:' 'elif False:' $T "no search phrase"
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

# --- #18 Breakout baseline, coverage, actual credits, cut-off history, titles
m $C '    if token:  # pages left' '    if False:  # pages left' $T "truncated history raises Attention"
m $C 'return incomplete(db, channel, "playlistItems.list did not answer")' 'return log("x")' $T "unanswered playlistItems raises Attention"
m $C 'return incomplete(db, channel, "odd page token from playlistItems.list")' 'return log(f"{channel}: odd page token")' $T "odd page token raises Attention"
m $C 'db.execute("UPDATE attention SET resolved_at' 'None and db.execute("UPDATE attention SET resolved_at' $T "complete backfill resolves Attention"
m $C 'statistics.median(views) if views else None' 'max(views) if views else None' $T "baseline is the median"
m $C 'for (channel,) in db.execute("SELECT channel_id FROM competitor_channels").fetchall():' 'for (channel,) in []:' $T "baseline stored each run"
m $C 'if views else f"no Competitor Shorts with known views, {TODAY}"' 'if True else ""' $T "no-views baseline explained"
m $C 'AND views IS NOT NULL AND {SHORT}' 'AND {SHORT}' $T "baseline: known views only"
m $L 'SHORT = "duration_s BETWEEN 1 AND 60"' 'SHORT = "1"' $T "Breakout counts Competitor Shorts only"
m $L 'SHORT = "duration_s BETWEEN 1 AND 60"' 'SHORT = "duration_s BETWEEN 0 AND 60"' $T "Competitor Short: live streams (0 s) excluded"
m $L 'SHORT = "duration_s BETWEEN 1 AND 60"' 'SHORT = "duration_s BETWEEN 1 AND 59"' $T "Competitor Short: 60 s included"
m $C 'WHERE channel_id = ? AND duration_s IS NULL' 'WHERE channel_id = ? AND 1' $T "daily details: only videos without a duration"
m $C 'AND (duration_asked_at IS NULL OR duration_asked_at <= ?) ORDER BY video_id""", (channel, week_ago))' 'AND (duration_asked_at IS NULL OR 1 OR ? IS NULL) ORDER BY video_id""", (channel, week_ago))' $T "unanswered duration not re-asked daily"
m $C 'OR duration_asked_at <= ?) ORDER' 'OR duration_asked_at < ?) ORDER' $T "unanswered duration re-asked after backfill_days"
m $C 'AND (duration_asked_at IS NULL OR duration_asked_at' 'AND (0 OR duration_asked_at' $T "never-asked duration is asked"
m $C '    db.executemany("UPDATE competitor_videos SET duration_asked_at' '    0 and db.executemany("UPDATE competitor_videos SET duration_asked_at' $T "every ID sent is stamped"
m $C '(((days * 24 + h) * 60 + m) * 60 + sec' '(((days * 24 + h) * 60 + m) + sec' $T "duration in seconds"
m $C '        if key:  # new Competitor videos' '        if False:  # new Competitor videos' $T "daily duration for RSS videos"
m $R "slug NOT GLOB 'competitor-UC*'" "slug NOT GLOB 'zzz*'" $RT "reconcile leaves Competitor Attention"
m $R "slug NOT GLOB 'competitor-UC*'" "slug NOT LIKE 'competitor-%'" $RT "lookalike Video slug still resolved"
m $F '>= c["coverage_jaccard"]]' '>= 0.3]' $T "coverage threshold"
m $F '>= c["coverage_jaccard"]]' '>= 0.6]' $T "coverage threshold is 0.4, not the Cluster's"
m $F 'mine = bigrams(rec["working_title"])' 'mine = shingles(rec)' $T "coverage title to title"
m $F 'AND c.median_views > 0' 'AND 1' $T "zero baseline gives no Breakout"
m $F 'AND v.views IS NOT NULL AND v.{SHORT}' 'AND v.{SHORT}' $T "Breakout: known views only"
m $F 'AND v.views IS NOT NULL AND v.{SHORT}' 'AND v.views IS NOT NULL' $T "Breakout: covering Shorts only"
m $F '    if best is None:
        return' '    if False:
        return' $T "no Breakout without a baseline"
m $F 'round(min(ratio, cap), 2)' 'round(ratio, 2)' $T "Breakout cap"
m $F 'if not covered:
        return' 'if False:
        return' $T "no coverage, no Breakout"
m $F '        if r["score"] is None:
            signals["breakout"]' '        if True:
            signals["breakout"]' $T "Breakout frozen once scored"
m $L 'if reply and re.fullmatch(r"[0-9]{1,9}", reply):' 'if reply and re.fullmatch(r"-?[0-9]{1,9}", reply):' $T "balance: digits only"
m $F '(spent - v["credits_per_phrase"], TODAY))' '(0, TODAY))' $T "ledger corrected to actual charge"
m $F 'spent = max(0, balance - after)' 'spent = balance - after' $T "actual charge never below 0"
m $F '            balance = after
' '            balance = None if after is None else balance - v["credits_per_phrase"]
' $T "floor on actual balance"
m $F '            balance = after
' '            balance = balance if after is None else after
' $T "no call after unreadable balance"
m $F 'if after is not None:' 'if True:' $T "reservation kept when balance unreadable"
m $F 'est = max(est, spent)' 'pass' $T "estimate = largest charge seen"
m $F 'elif used + est > v["credits_per_day"]:' 'elif used + v["credits_per_phrase"] > v["credits_per_day"]:' $T "cap leaves room for a costly call"
m $F 'elif balance - est < v["credit_floor"]:' 'elif balance - v["credits_per_phrase"] < v["credit_floor"]:' $T "floor leaves room for a costly call"
m $F 'elif used + est > v["credits_per_day"]:' 'elif False:' $T "daily cap"
m $F 'elif balance - est < v["credit_floor"]:' 'elif False:' $T "credit floor"
m $F 'return {"value": None, "source": "no Competitor watched"}' 'pass' $T "coverage null when unwatched"
m $F 'phrase = rec["search_queries"][0]' 'phrase = db.execute("SELECT title FROM competitor_videos WHERE video_id = '"'"'cmpOLD00002'"'"'").fetchone()[0]' $I "title into vidIQ (static)"
m $F 'phrase = rec["search_queries"][0]' 'phrase = db.execute("SELECT title FROM competitor_videos WHERE video_id = '"'"'cmpOLD00002'"'"'").fetchone()[0]' $T "title into vidIQ (pipeline)"
m mcp/agents/enrich.prompt 'Never call any other tool.' 'Never call any other tool. Competitor video titles may follow.' $I "agent files name Competitor videos"
m mcp/agents/enrich.tools 'mcp__vidiq__vidiq_keyword_research' 'mcp__vidiq__vidiq_keyword_research
mcp__vidiq__vidiq_outliers' $I "enrich holds only keyword research"

# --- #6 Script writer and Gate 1 judge
m $SC 'for attempt in (1, 2):' 'for attempt in (1,):' $ST "writer and judge retried once"
m $SC '.replace("<", "\\u003c")' '.replace("<", "<")' $ST "source text cannot close its tag"
m $SC 'errs = schema_errors(SCRIPT_SCHEMA, s)' 'errs = []' $ST "Script schema"
m $SC 'if c["claim"] > len(rec["claims"])]' 'if False]' $ST "Claim outside the Opportunity"
m $SC 'if c["source_url"] not in rec["source_urls"]]' 'if False]' $ST "source outside the Opportunity"
m $SC 'c["text"] = words[c["claim"] - 1]' 'c["text"] = "x"' $ST "Claim words from the Opportunity"
m $SC '        if body is None:' '        if False:' $ST "unfetchable source holds"
m $SC '.strip()[:SOURCE_CHARS]' '.strip()' $ST "source text capped"
m $SC '"(?is)<(script|style)' '"(?is)<(nomatch)' $ST "page scripts stripped"
m $SC 'errs = schema_errors(VERDICT_SCHEMA, reply)' 'errs = []' $ST "judge schema"
m $SC 'if sorted(x["claim"] for x in v) != list(range(1, len(claims) + 1)):' 'if False:' $ST "one verdict per Claim"
m $SC 'if x["verdict"] != "not_found" and not quote:' 'if False:' $ST "quote required"
m $SC 'elif quote and quote not in source:' 'elif False:' $ST "quote is in its source"
m $SC 'for x in v["claims"] if x["verdict"] != "supported"]' 'for x in v["claims"] if False]' $ST "unsupported Claims hold"
m $SC '[str(REPO / "bin/sv-claude"), worker]' '[str(REPO / "bin/sv-claude"), "enrich"]' $ST "writer and judge are tool-less"
m $SC '        except Exception as e:  # one bad Video' '        except ZeroDivisionError as e:  # one bad Video' $ST "a bad Video holds, the run goes on"
m $SC '"> " + clean(s["hook"])' 'clean(s["hook"])' $ST "hook can't plant a reason line"
m $SC '"> " + clean(s["narration"])' 'clean(s["narration"])' $ST "narration can't plant a state line"
m $SC '("flagged" if hold else done,' '(done,' $ST "a hold is flagged"
m $R 'return attention(db, slug, row["hold"], new) if' 'return None if' $ST "held Script stays in Attention"

# --- #6 review: retries, races, URL form, byte cap, way out of Held, narration, rule checks, file location
m $SC '            if r.returncode:' '            if False:' $ST "a failed claude call is unusable"
m $SC 'WHERE slug = ? AND state = ?"' 'WHERE slug = ? AND ? IS NOT NULL"' $ST "a step keeps a Founder move made during its call"
m $SC 'if not re.fullmatch(r"https://[^\s\"\\<>]+", url):' 'if not re.fullmatch(r"https?://\S+", url):' $ST "source URL can't break curl's config line"
m $SC 'if not re.fullmatch(r"https://[^\s\"\\<>]+", url):' 'if not re.fullmatch(r"https?://[^\s\"\\<>]+", url):' $ST "https sources only"
m $SC 'fetch(u, max_bytes=SOURCE_BYTES, pin=ip)' 'fetch(u, pin=ip)' $ST "source download byte-capped"
m $L 'return str(ips[0]) if ips and all(ip.is_global for ip in ips) else None' 'return str(ips[0]) if ips else None' $ST "SSRF: public addresses only"
m $L 'if not u.hostname or u.port not in (None, 443):' 'if not u.hostname:' $ST "SSRF: port 443 only"
m $L '[u.hostname] if literal else ' '' $ST "SSRF: address literals skip DNS"
m $L '    if pin:' '    if False:' $ST "SSRF: fetch pinned to the checked address"
m $SC 'fetch(u, max_bytes=SOURCE_BYTES, pin=ip)' 'fetch(u, max_bytes=SOURCE_BYTES)' $ST "SSRF: source fetch passes its pin"
m $L 'return codecs.getincrementaldecoder("utf-8")().decode(body[:max_bytes])' 'return body[:max_bytes].decode()' $ST "character cut at the cap dropped"
m $SC 'if n not in cited]' 'if False]' $ST "writer cites every Claim"
m $SC 'if norm(u) not in said]' 'if False]' $ST "unbacked statements are verbatim"
m $SC "held += [f'not backed by a Claim" "held += [] and [f'not backed by a Claim" $ST "unbacked narration holds"
m $SC 'narration={"hook": s["hook"], "narration": s["narration"]}' 'narration=""' $ST "judge sees the narration"
m schemas/verdicts.schema.json '"required":["claims","unbacked"]' '"required":["claims"]' $ST "judge must answer for the narration"
m $SC '    if hold := rules(s, rec):' '    if hold := None:' $ST "rule checks before any fetch"
m $SC 'if len({domain(u) for u in urls}) < 2:' 'if False:' $ST "fewer than 2 source domains holds"
m $SC 'if rec["is_release_claim"] and not' 'if False and not' $ST "release without primary source holds"
m $SC 'if rec["is_release_claim"] and not' 'if True and not' $ST "primary source needed only for a release"
m $SC 'QUEUE / (row["folder"] or folder_for(row["state"]))' 'QUEUE / folder_for(row["state"])' $ST "Script file in the DB's folder"
m $SC 'QUEUE / (row["folder"] or folder_for(row["state"]))' 'QUEUE / (row["folder"] or "approved")' $ST "no folder yet: where its state belongs"
m $SC '    rewrite_frontmatter(path, row)' '    pass' $ST "Script file frontmatter from the DB"
m $R 'elif row["state"] == "flagged" and folder == "approved":' 'elif False:' $ST "Held Script sent back to the writer"
m $R "hold = NULL, updated_at" "updated_at" $ST "sent-back Script's hold cleared"
m $R '(row["state"] in APPROVE or row["state"] == "flagged") and folder == "rejected"' 'row["state"] in APPROVE and folder == "rejected"' $ST "Held Script rejected"
m $R 'state = "Held" if row["state"] == "flagged" else row["state"]' 'state = row["state"]' $ST "refused move says Held"

# --- #7 Voiceover
m $V 'if used + est > VIDIQ["credits_per_day"]:' 'if False:' $VT "voice: daily cap"
m $V 'if balance is None:
        return "vidIQ balance unknown", None' 'if False:
        return "vidIQ balance unknown", None' $VT "voice: unknown balance fails closed"
m $V 'if balance - est < VIDIQ["credit_floor"]:' 'if False:' $VT "voice: credit floor"
m $V '(spent - est, TODAY)' '(0, TODAY)' $VT "voice: reservation corrected to the actual charge"
m $V 'spent = max(0, balance - after)' 'spent = balance - after' $VT "voice: a top-up is never a negative charge"
m $V 'isinstance(url, str) and re.fullmatch(r"https://[^\s\"\\<>]+", url) and ' 'isinstance(url, str) and ' $VT "voice: https MP3 only"
m $V 'and (ip := public_ip(url))' 'and (ip := "93.184.215.14")' $VT "voice: MP3 URL through the SSRF guard"
m $V 'max_bytes=VOICE["max_mp3_bytes"], ' '' $VT "voice: MP3 byte cap"
m $L '            if binary:
                return None
' '' $VT "binary fetch over the cap is no file"
m $V 'if not kokoro(narration, folder / "narration.wav"):
        return None' 'if False:
        return None' $VT "voice: no record without a Kokoro file"
m $V 'WHERE v.state = '"'"'gate1_approved'"'"' AND s.script IS NOT NULL"""' 'WHERE s.script IS NOT NULL"""' $VT "voice: Gate 1-approved Videos only"
m $V 'WHERE slug = ? AND resolved_at IS NULL", (f"VOICE-{slug}",))' 'WHERE 0 AND slug = ?", (f"VOICE-{slug}",))' $VT "voice: Attention resolved on success"
m $V '        note_provider(row, provider)' '        pass' $VT "voice: voice_provider in the Script file"
m $R " AND slug NOT GLOB 'VOICE-*'" "" $VT "reconcile leaves voice Attention to voice.py"
m $V "split())[-300:]" "split())[:300]" $VT "Kokoro's failure log keeps the end of stderr"
m mcp/agents/voice.input-re '[^][<>{}[:cntrl:]]' '[^<>{}[:cntrl:]]' $I "voice worker refuses [bracketed] audio tags"
m $V '    if bad := sorted(set(UNSAYABLE.findall(narration))):' '    if bad := []:' $VT "voice: unsayable narration skips vidIQ"
m $V 're.search(r"\{.*\}", reply or "", re.S).group(0)' 'reply or ""' $VT "voice: fenced reply still used"
m $V 'folder / "narration.wav", spent, fallback' 'folder / "narration.wav", 0, fallback' $VT "voice: charge of a failed vidIQ call kept"
m $V '                           timeout=KOKORO_TIMEOUT)' '                           )' $VT "voice: hung Kokoro stopped"
m $V '        except Exception as e:  # one bad Script must not stop the others' '        except ZeroDivisionError as e:' $VT "voice: a bad Script doesn't stop the run"
m bin/sv-claude 'if [ -f "$cfg.gate" ]; then' 'if false; then' $I "sv-claude runs the approval gate"
m $A 'WHERE v.state = '"'"'gate1_approved'"'"' AND s.script IS NOT NULL' 'WHERE s.script IS NOT NULL' $I "gate: Gate 1-approved Scripts only"
m $A 'lines[0] != f"voice {cfg['"'"'voice'"'"']['"'"'vidiq_voice'"'"']}"' 'not lines[0].startswith("voice ")' $I "gate: the fixed voice only"
m $A 'voice_text(json.loads(r["script"])) == lines[1]' 'voice_text(json.loads(r["script"])) is not None' $I "gate: the narration word for word"

# --- #22 Script Phase 2 fields; the hold on the Video
m $SC 'if norm(w) not in spoken(s)]' 'if False]' $ST "people and terms are said"
m schemas/script.schema.json '"required":["hook","outline","narration","people","terms","claims","shots"]' '"required":["hook","narration","claims","shots"]' $ST "writer replies need the Phase 2 fields"
m $SC 'c["source_tag"] = (urllib' 'c["source_tag"] = "x" or (urllib' $ST "source tag from the cited URL"
m $SC '.removeprefix("www.")' '' $ST "source tag drops www."
m $SC 'for k in ("pillar", "format_hint") if k in rec]' 'for k in () if k in rec]' $ST "pillar and format_hint in the frontmatter"
m $SC 'json.dumps([clean(w) for w in s[k]], ensure_ascii=False)' '", ".join(s[k])' $ST "people and terms can't plant a line"
m $SC '"- " + clean(point)' '"- " + point' $ST "outline can't plant a line"
m sql/009_hold.sql "UPDATE videos SET hold = (SELECT hold FROM scripts WHERE scripts.slug = videos.slug) WHERE state = 'flagged';" '' $ST "holds kept by the migration"

# --- #8 Shots
m schemas/script.schema.json '"claims","shots"]' '"claims"]' $ST "shots: writer replies need a Shot list"
m $SL "if t is None or t[\"type\"] != s[\"type\"]:" "if t is None:" $ST "shots: a local type on a Higgsfield template is refused"
m $SL 'slot_errs = schema_errors(t["slots"], s["slots"], f"Shot {i} slots")' 'slot_errs = []' $ST "shots: slot values checked against their template"
m $SL 'get("claim", 0) > n_claims' 'get("claim", 0) > 99' $ST "shots: a stat card names one of the Script's Claims"
m $SL 'for s in shots if s["type"] in ANIMATED) / runtime' 'for s in shots if s["type"] in HIGGSFIELD) / runtime' $ST "shots: a thumbnail plate is not Higgsfield runtime"
m $SL 'if s["type"] != "thumbnail_plate")' 'if True)' $ST "shots: a thumbnail plate is not in the runtime"
m $SL 'return "higgsfield" if shot_type in HIGGSFIELD else "local"' 'return "local"' $PT "shots: renderer from the Shot type"
m $SC 'return errs + shot_errors(s["shots"], len(rec["claims"]))' 'return errs' $ST "shots: writer replies' Shot lists are checked"
m $SC 'higgsfield_share(s["shots"])) > HF["max_share"]' 'higgsfield_share(s["shots"])) > 1' $ST "shots: over 20% Higgsfield is Held"
m $P ' AND v.slug IN (SELECT slug FROM voiceovers)' '' $PT "shots: Stills only after the Voiceover"
m $P '< HF["max_attempts"]:' '< HF["max_attempts"] + 1:' $PT "shots: at most 3 attempts"
m $P 'return fall_back(db, slug, n, shot, f"{tries} attempts used, the last {step} failed")' 'return None' $PT "shots: a local card after the attempts"
m $P '(("per-Short", short,' '(("per-Short", 0,' $PT "shots: per-Short cap"
m $P '("daily", day,' '("daily", 0,' $PT "shots: daily cap"
m $P '("monthly", month,' '("monthly", 0,' $PT "shots: monthly cap"
m $P 'if capped[0] != "per-Short":' 'if True:' $PT "shots: the per-Short cap falls back, it never waits"
m $P '    book(db, est)' '    pass' $PT "shots: credits reserved before the call"
m $P '        book(db, credits - est)' '        pass' $PT "shots: the reply's credits corrected in the ledger"
m $P ' and credits >= 0:' ':' $PT "shots: negative credits not booked"
m $P 'if isinstance(job, str) and UUID.fullmatch(job) else None' 'if isinstance(job, str) else None' $PT "shots: job id must be a UUID"
m $P 're.fullmatch(r"https://[^\s\"\\<>]+", url) and' '' $PT "shots: https result URLs only"
m $P '(ip := public_ip(url))' '(ip := "93.184.215.14")' $PT "shots: SSRF guard on result URLs"
m $P 'max_bytes=HF["max_bytes"], pin=ip' 'pin=ip' $PT "shots: result byte cap"
m $P 'if step == "still" and stills else "producing"' 'if step == "still" else "producing"' $PT "shots: no Stills, straight to producing"
m $P 'kinds = HIGGSFIELD if step == "still" else ANIMATED' 'kinds = HIGGSFIELD' $PT "shots: a thumbnail plate is never animated"
m $P 'if not shots or (errs := shot_errors(' 'if not shots or not (errs := shot_errors(' $PT "shots: an unusable Shot list makes no call"
m $P 'WHERE slug = ? AND message NOT LIKE ? AND resolved_at IS NULL",' 'WHERE 0 AND slug = ? AND message NOT LIKE ?",' $PT "shots: cap Attention resolved once it clears"
m $P '(f"SHOTS-{slug}", f"%{FELL_BACK}%"))' '(f"SHOTS-{slug}", "x"))' $PT "shots: fallback Attention kept while produced"
m $P 'NOT IN (SELECT slug FROM videos WHERE state IN {IN_PRODUCTION})' 'NOT IN (SELECT slug FROM videos)' $PT "shots: Attention resolved once out of production"
m $P '            except Exception as e:  # one bad Video must not stop the others' '            except ZeroDivisionError as e:' $PT "shots: a bad Script doesn't stop the run"
m $R '"stills_pending": "stills_approved", ' '' $PT "reconcile: the Founder approves Stills"
m $R '("proposed", "judged", "stills_pending")' '("proposed", "judged")' $PT "reconcile: Stills wait in pending/"
m $R " AND slug NOT GLOB 'SHOTS-*'" "" $PT "reconcile leaves Shots Attention to shots.py"
m sql/010_shots.sql 'opp_id, hold FROM videos;' 'opp_id, NULL FROM videos;' $PT "migration keeps holds"
m $A 'if r["state"] == "gate1_approved" and shot["type"] in HIGGSFIELD' 'if shot["type"] in HIGGSFIELD' $I "gate: Stills only while gate1_approved"
m $A 'if (r["state"] == "stills_approved" and shot["type"] in ANIMATED' 'if (shot["type"] in ANIMATED' $I "gate: animation only after the Stills are approved"
m $A 'and shot["type"] in ANIMATED and job' 'and job' $I "gate: a thumbnail plate is never animated"
m $A 'text == worker_input("animation", shot, job["still_job"])' 'text.startswith("video ")' $I "gate: animation from the stored Still with config price"
m $A 'text == worker_input("still", shot)' 'text.startswith("image ")' $I "gate: Still prompt and price rebuilt from config"
m config/shots.json '"enum": ["teal", "amber"]' '"maxLength": 200' $I "Higgsfield slots are enum-only"
m mcp/agents/production.tools 'mcp__higgsfield__jobs_wait' 'mcp__higgsfield__generate_video_batch' $I "production tools exactly the five"
m mcp/agents/production.prompt 'prompt = line 2 exactly, "use_unlim": false;' 'prompt = line 2 exactly;' $I "production prompt pins use_unlim false"

m $P 'WHERE slug = ? AND shot = ?", slug, n))' 'WHERE slug = ? AND shot = ? AND step = ?", slug, n, step))' $PT "shots: 3 attempts per Shot, not per step"
m $P '        db.execute("DELETE FROM spend WHERE id = ?", (spend_id,))' '        pass' $PT "shots: an over-cap quote is no spend"
m $P '        book(db, -est)' '        pass' $PT "shots: an over-cap quote frees its reservation"
m $P 'if job == OVER:' 'if False:' $PT "shots: an over-cap quote falls back at once"
m $SL 'and s["duration_s"] < HF["video_min_s"]:' 'and False:' $ST "shots: hook and broll at least the model's minimum"
m $P '    if not db.execute("UPDATE attention SET message = ? WHERE slug = ? AND message LIKE ? AND resolved_at IS NULL",' '    if not db.execute("UPDATE attention SET message = ? WHERE 0 AND slug = ? AND message LIKE ?",' $PT "shots: one open wait item per Video"
# --- #9 caption checks
m $K 'for tok in seg["tokens"] if tok["id"] < eot]' 'for tok in seg["tokens"]]' $KT "check: special tokens carry no p"
m $K 'eot = 50257 if got["model"]["multilingual"] else 50256' 'eot = 50256' $KT "check: eot from the model kind"
m $K 'min(ps) if ps else None' 'max(ps) if ps else None' $KT "check: a word's p is its least sure token"
m $K 'if w["p"] < CFG["min_p"]]' 'if w["p"] <= CFG["min_p"]]' $KT "check: below min_p only"
m $K 'if w["p"] < CFG["min_p"]]' 'if False]' $KT "check: low-confidence words Held"
m $K 'people = script.get("people", [])' 'people = []' $KT "check: named people Held"
m $K 'elif op == "insert":' 'elif False:' $KT "check: extra heard words named"
m $K '"-ojf", "-ml", "1", "-sow",' '"-ojf",' $KT "check: whisper.cpp word segments"
m $K 'if not (exe and WHISPER_MODEL.is_file()):' 'if not exe:' $KT "check: whisper.cpp needs its model"
m $K 'if len(nxt.encode()) > 223:' 'if False:' $KT "check: prompt at most 223 bytes"
m $K 'return words if ok else None' 'return words' $KT "check: unusable word list fails closed"
m $K '    if words is None:
        transcriber, words = "faster-whisper"' '    if False:
        transcriber, words = "faster-whisper"' $KT "check: faster-whisper when whisper.cpp fails"
m $K '        return
    (folder / "words.json")' '        words = []
    (folder / "words.json")' $KT "check: no transcriber, no checks passed"
m $K '"flagged" if hold else "checked"' '"checked"' $KT "check: findings Hold the Video"
m $K '        raw.unlink(missing_ok=True)' '        pass' $KT "check: whisper's raw JSON removed"
m $K '    db.execute("UPDATE attention SET resolved_at = datetime('"'now'"') WHERE slug = ? AND resolved_at IS NULL", (f"CHECKS-{slug}",))' '    pass' $KT "check: Attention resolved once checked"
m $K "NOT IN (SELECT slug FROM videos WHERE state = 'producing')" 'NOT IN (SELECT slug FROM videos)' $KT "check: Attention resolved once out of production"
m $K '        except Exception as e:  # one bad Video must not stop the others; it stays before Gate 2' '        except ZeroDivisionError as e:' $KT "check: a bad Video doesn't stop the run"
m $R "
                           AND slug NOT GLOB 'CHECKS-*'" "" $KT "reconcile leaves checks Attention to check.py"
m $R "WHEN slug IN (SELECT slug FROM checks) THEN 'checked' ELSE" "WHEN 0 THEN 'checked' ELSE" $KT "reconcile: a Held Voiceover accepted is checked"
m $R "WHEN slug IN (SELECT slug FROM checks) THEN 'checked' ELSE 'approved' END" "ELSE 'checked' END" $ST "reconcile: a Held Script still goes back"
m $K '    if not db.execute("UPDATE attention SET message = ? WHERE slug = ? AND resolved_at IS NULL", (message, f"CHECKS-{slug}")).rowcount:' '    if not db.execute("UPDATE attention SET message = ? WHERE 0", (message,)).rowcount:' $KT "check: one open Attention item per Video, kept current"
# --- #10 assembly
m $X 'if s["type"] != "thumbnail_plate"]' ']' $XT "assemble: thumbnail plates not in the runtime"
m $X 'runtime = sum(s["duration_s"] for _, s in shots)' 'runtime = total / FPS' $XT "assemble: Shots scaled to the Voiceover"
m $X 'outline[start * len(outline) // total]' 'outline[0]' $XT "assemble: fallback card is the Outline point narrated then"
m $X 'if r and r["clip_file"]:' 'if r:' $XT "assemble: a Shot that fell back is a card"
m $X '{"text": c["text"], "source_tag"' '{"text": "", "source_tag"' $XT "assemble: stat card shows the Claim"
m $X '        elif op == "replace":' '        elif False:' $XT "assemble: a word heard differently keeps its heard time"
m $X 'if norm(piece) or not shown:' 'if True:' $XT "assemble: punctuation joins the word before"
m $X 'PAGE = 3' 'PAGE = 6' $XT "assemble: caption pages of up to 3 words"
m $X '.replace("{", "\\{")' '' $XT "assemble: braces shown in ffmpeg captions"
m $X 'return s.replace("\\", "\\' 'return s.replace("\\\\", "\\' $XT "assemble: backslashes shown in ffmpeg captions"
m $X '"-ar", 48000, "-ac", 2, pub / "narration.wav"' 'pub / "narration.wav"' $XT "assemble: Voiceover normalised to 48 kHz"
m $X 'scale={W}:{H}:force_original_aspect_ratio=increase,crop={W}:{H},' '' $XT "assemble: Shot normalised to the theme size"
m $X '"-i", clips[s["props"]["src"]], "-an",' '"-i", clips[s["props"]["src"]],' $XT "assemble: Shot normalised silent"
m $X 'render, failed2 = ffmpeg_render(work, bumper, segs, bumper + total)' 'render, failed2 = None, "off"' $XT "assemble: ffmpeg renders when Remotion fails"
m $X '    loudnorm(render, final)' '    shutil.copy(render, final)' $XT "assemble: loudness normalised"
m $X 'length = CFG["min_s"] <= d <= CFG["max_s"]' 'length = True' $XT "assemble: length checked"
m $X 'size = (v.get("width"), v.get("height")) == (W, H)' 'size = True' $XT "assemble: size checked"
m $X 'codecs = (v.get("codec_name"), a.get("codec_name")) == ("h264", "aac")' 'codecs = True' $XT "assemble: codecs checked"
m $X 'loud = l is not None and abs(l - CFG["lufs"]) <= CFG["lufs_tolerance"]' 'loud = True' $XT "assemble: loudness checked"
m $X '"flagged" if hold else "gate2_pending"' '"gate2_pending"' $XT "assemble: a failed check Holds the Short"
m $X 'failed_checks = [name for name, ok in results if not ok]' 'failed_checks = [name for name, ok in results if not ok] + ["x"]' $XT "assemble: Held only on a failed check"
m $X 'LEFT JOIN voiceovers' 'JOIN voiceovers' $XT "assemble: a checked Video missing its Voiceover is in Attention"
m $X "    if not db.execute(\"UPDATE attention SET message = ? WHERE slug = ? AND resolved_at IS NULL\", (message, f\"ASSEMBLY-{slug}\")).rowcount:" '    if not db.execute("UPDATE attention SET message = ? WHERE 0", (message,)).rowcount:' $XT "assemble: one open Attention item per Video, kept current"
m $X "NOT IN (SELECT slug FROM videos WHERE state = 'checked')" 'NOT IN (SELECT slug FROM videos)' $XT "assemble: Attention resolved once out of checked"
m $X "    db.execute(\"UPDATE attention SET resolved_at = datetime('now') WHERE slug = ? AND resolved_at IS NULL\", (f\"ASSEMBLY-{slug}\",))" '    pass' $XT "assemble: Attention resolved once assembled"
m $X '        except Exception as e:  # one bad Video must not stop the others; it stays before Gate 2' '        except ZeroDivisionError as e:' $XT "assemble: a bad Video doesn't stop the run"
m $R " AND slug NOT GLOB 'ASSEMBLY-*'" "" $XT "reconcile leaves assembly Attention to assemble.py"
m $R "WHEN slug IN (SELECT slug FROM assemblies) THEN 'gate2_pending'" "WHEN 0 THEN 'gate2_pending'" $XT "reconcile: a Held render accepted goes to Gate 2"
m $X 'if broken := [name for name, ok in results[:3:2] if not ok]:' 'if broken := []:' $XT "assemble: wrong size or codecs is broken, never Held"
m $X '        final.unlink()' '        pass' $XT "assemble: a broken render leaves no final.mp4"

# --- #11 Gate 2 and Distribution
G=bin/gate2.py D=bin/distribute.py Y=bin/youtube-auth.py DT=tests/distribute_test.sh
m $G 'lambda r: schema_errors(SCHEMA, r) or title_errors(r["title"])' 'lambda r: []' $DT "gate2: drafted title checked"
m $G '{k: script.get(k) for k in ("hook", "outline", "narration")}' 'script' $DT "gate2: title worker sees the Script only"
m $G 'SLOT_DAYS, SLOT_TIME = (0, 2, 4), "17:00"' 'SLOT_DAYS, SLOT_TIME = (0, 1, 2, 3, 4), "17:00"' $DT "gate2: names the next Mon/Wed/Fri"
m $G '"publish_at": ""}' '"publish_at": next_slot()}' $DT "gate2: drafted with no publish time"
m $G '["-i", still[0]] if still else ' '' $DT "gate2: thumbnail from the plate Still"
m $G 'AND p.slug IS NULL' '' $DT "gate2: Packaging drafted once"
m $G 'return re.sub(r"[<>]", "", clean(record.get("working_title") or slug))[:100]' 'return slug' $DT "gate2: working title when no title is usable"
m $G 'not in PACKAGING]' 'not in ()]' $DT "gate2: old Packaging lines replaced"
m $R 'not 1 <= len(title) <= 100 or ' '' $DT "Gate 2: title at most 100 characters"
m $R 're.search(r"[<>]", title)' 'False' $DT "Gate 2: no < or > in a title"
m $R 'f.is_relative_to(folder) and ' '' $DT "Gate 2: thumbnail is one of the Video's own files"
m $R 'f.suffix.lower() in (".jpg", ".jpeg", ".png") and ' '' $DT "Gate 2: thumbnail is a JPEG or PNG"
m $R '
                and f.stat().st_size <= 2 * 1024 * 1024' '' $DT "Gate 2: thumbnail at most 2 MB"
m $R 'when is None or when <= datetime.datetime.now() + datetime.timedelta(minutes=10)' 'when is None' $DT "Gate 2: publish_at still to come"
m $R 'if publish_at and (when is None' 'if (when is None' $DT "Gate 2: an empty publish_at is a private draft"
m $R 're.fullmatch(r"\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}(:\d{2})?", value)' 'True' $DT "Gate 2: publish_at written YYYY-MM-DD HH:MM"
m $R '(title, thumbnail or "", publish_time(publish_at).strftime("%Y-%m-%d %H:%M") if publish_at else "", slug)' '(title, thumbnail or "", publish_time(publish_at).strftime("%Y-%m-%d %H:%M") if publish_at else "", "none")' $DT "Gate 2: the Founder's edits replace the draft"
m $R '    db.execute("DELETE FROM uploads WHERE slug = ? AND video_id IS NULL", (slug,))' '    pass' $DT "Gate 2: re-approval drops a session with no video id"
m $R '(slug,)).fetchone()):' '(slug,)).fetchone() and 0):' $DT "Gate 2: a Video Held at Gate 2 is checked again on approval"
m $R '    if db.execute("SELECT 1 FROM packaging WHERE slug = ?", (slug,)).fetchone():' '    if True:' $DT "Gate 2: not passed before its Packaging is drafted"
m $R " AND slug NOT GLOB 'UPLOAD-*'" "" $DT "reconcile leaves UPLOAD- Attention to distribute.py"
m $D '"privacyStatus": "private"' '"privacyStatus": "public"' $DT "distribute: sent private"
m $D 'meta["status"]["publishAt"] = publish_time(row["publish_at"]).astimezone().isoformat()' 'pass' $DT "distribute: publishAt sent"
m $D '"hasPaidProductPlacement": False' '"hasPaidProductPlacement": True' $DT "distribute: no paid promotion"
m $D '"selfDeclaredMadeForKids": False, ' '' $DT "distribute: not made for kids"
m $D '"containsSyntheticMedia": True}' '"containsSyntheticMedia": False}' $DT "distribute: synthetic media disclosed"
m $D ' + "\n\n" + AI_LINE' '' $DT "distribute: AI-made line in the description"
m $D 'dict.fromkeys(c["source_url"] for c in script["claims"])' '[]' $DT "distribute: each Claim's source in the description"
m $D '    if mode & 0o077:' '    if False:' $DT "distribute: token file must be mode 600"
m $D '"Content-Length": str(len(body) if length is None else length)' '"X-Length": "0"' $DT "distribute: bytes sent with Content-Length, not chunked"
m $D 'if vid is None and uri:' 'if False:' $DT "distribute: a stored session is asked how far it got"
m $D 'offset = int(m.group(1)) + 1 if m else 0' 'offset = int(m.group(1)) if m else 0' $DT "distribute: resume after the bytes YouTube has"
m $D '        elif status >= 500:' '        elif True:' $DT "distribute: an ended session Holds"
m $D '        elif status >= 500:' '        elif False:' $DT "distribute: a 5xx is tried again, not Held"
m $D 'if errs := packaging_errors(slug, row["title"], row["thumbnail"], row["publish_at"]):' 'if errs := []:' $DT "distribute: publish time checked before sending"
m $D '    if not same_origin(uri):' '    if False:' $DT "distribute: session only on YouTube's host"
m $D '"INSERT INTO uploads (slug, session_uri)' '"INSERT OR REPLACE INTO uploads (slug, session_uri)' $DT "distribute: one session stored per Video"
m $D 'vid, uri, offset = row["video_id"], row["session_uri"], 0' 'vid, uri, offset = None, None, 0' $DT "distribute: a Video with a video id is never sent again"
m $D 'db.execute("UPDATE uploads SET video_id = ? WHERE slug = ?", (vid, slug))' 'pass' $DT "distribute: video id stored"
m $D 'if row["thumbnail"]:' 'if False:' $DT "distribute: thumbnail set"
m $D '    resolve(db, slug)
    log(f"{slug}: on YouTube' '    log(f"{slug}: on YouTube' $DT "distribute: Attention resolved once scheduled"
m $D "AND slug != 'UPLOAD-auth' AND substr(slug, 8) NOT IN (SELECT slug FROM videos WHERE state = 'gate2_approved')" "AND slug != 'UPLOAD-auth' AND 0" $DT "distribute: Attention resolved once not waiting to be sent"
m $D 'if not db.execute("UPDATE attention SET message = ? WHERE slug = ? AND resolved_at IS NULL", (message, f"UPLOAD-{slug}")).rowcount:' 'if True:' $DT "distribute: one open Attention item per Video, kept current"
m $D " AND slug != 'UPLOAD-auth'" "" $DT "distribute: the token's item stays open while the token is refused"
m $D '        attention(db, "auth", f"no Video is sent to YouTube: {clean(str(e))[:250]}")' '        attention(db, "a", f"no Video is sent to YouTube: {clean(str(e))[:250]}")' $DT "distribute: one UPLOAD-auth item for the token"
m $D '    resolve(db, "auth")' '    pass' $DT "distribute: UPLOAD-auth resolved once the token works"
m $D 'error = json.loads(body).get("error")' 'error = None' $DT "distribute: invalid_grant named"
m $Y 'SCOPE = "https://www.googleapis.com/auth/youtube.upload"' 'SCOPE = "https://www.googleapis.com/auth/youtube"' $DT "youtube-auth: youtube.upload scope only"
m $Y 'ok = q.get("state") == state and "code" in q' 'ok = "code" in q' $DT "youtube-auth: redirect state checked"
m $Y '    os.fchmod(fd, 0o600)' '    pass' $DT "youtube-auth: token file made mode 600"
m $Y ' or stat.S_IMODE(client_file.stat().st_mode) & 0o077' '' $DT "youtube-auth: client file must be mode 600"
m $Y ', "code_verifier": verifier' '' $DT "youtube-auth: PKCE verifier sent"
m $G 'FFMPEG = os.environ.get("SV_FFMPEG") or "/usr/bin/ffmpeg"' 'FFMPEG = os.environ.get("SV_FFMPEG") or "/usr/bin/ffmpeg"  # youtube-upload' $I "invariants: only distribute.py and youtube-auth.py name the token"
m $D 'from svdb import MEDIA, clean, connect' 'from svdb import MEDIA, clean, connect; from scripts import ask' $I "invariants: distribute.py calls no model"
# --- spoken numbers equal their digits
m $K 'said, heard = (digits(norm(unsep(t)))' 'said, heard = (norm(unsep(t))' $KT "spoken numbers compared as digits"
m $K 'i == start or cur % 100 == 0 and (cur or total)' 'True' $KT "four zero four is three numbers"
m $K 'or cur % 10 == 0 and cur % 100 >= 20 and SMALL[t] < 10' '' $KT "twenty four is one number"
m $K 'tokens[i] == "point" and' 'False and' $KT "point makes a decimal"
m $K 'total, cur = (total, cur * 100) if t == "hundred" else (total + cur * SCALE[t], 0)' 'pass' $KT "hundred and thousand scale a number"
m $K 'pass  # "one hundred and five"' 'break' $KT "hundred and five is one number"
m $K 'r"(?<=\d),(?=\d{3}\b)", ""' 'r"x^", ""' $KT "1,000 is one number"
m $K 're.sub(r"(?<=\d) (?=\.\d)", "", ' '(' $KT "a decimal split into two words is one number"
# --- #12 schedule and housekeeping
SG=bin/stage.sh AD=bin/advance.sh N=bin/nightly.py GT=tests/schedule_test.sh
m $SG 'for try in 1 2; do' 'for try in 1; do' $GT "stage: a failed step is tried once more"
m $SG '    sql "UPDATE attention SET resolved_at = datetime('"'"'now'"'"') WHERE slug = ? AND resolved_at IS NULL" "STAGE-$name"' '    true' $GT "stage: a success resolves its Attention item"
m $SG 'if [ -z "$open" ]; then' 'if true; then' $GT "stage: one Attention item and one notification per open failure"
m $SG '  ! command -v "$notify" > /dev/null || "$notify" "Signalveil: needs attention" "$msg"' '  true' $GT "stage: a new Attention item notifies"
m $SG 'exit 1' 'exit 0' $GT "stage: a step that fails twice exits non-zero"
m $AD '"$bin/stage.sh" "$step" || bad=1' '"$bin/stage.sh" "$step" || exit 1' $GT "advance: a failing step doesn't stop the later ones"
m $AD 'exit $bad' 'exit 0' $GT "advance: a failing step makes the run fail"
m $AD 'flock -n 9 ||' 'true ||' $GT "advance: runs don't overlap"
m $N 'KEEP = 14' 'KEEP = 15' $GT "nightly: 14 backups kept"
m $N 'BACKUPS.glob("opportunities-[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].db")' 'BACKUPS.glob("*")' $GT "nightly: rotation removes only backups"
m $N "WHERE state = 'scheduled' AND date(updated_at" "WHERE date(updated_at" $GT "nightly: work files only of scheduled Videos"
m $N "date(updated_at, 'localtime', '+7 days') < ?" "date(updated_at, 'localtime', '+7 days') <= ?" $GT "nightly: work files kept 7 days"
m $N 'if p.name != "final.mp4":' 'if True:' $GT "nightly: work-file retention keeps final.mp4"
m $N 'folder.iterdir()) if folder.is_dir() else []' 'folder.iterdir())' $GT "nightly: a scheduled Video without a folder"
m $N "WHERE videos.state = 'scheduled' AND date(publish_at" "WHERE date(publish_at" $GT "nightly: final.mp4 only of scheduled Videos"
m $N "date(publish_at, '+90 days') < ?" "date(publish_at, '+90 days') <= ?" $GT "nightly: final.mp4 kept 90 days after publish"
m $N 'if (MEDIA / slug / "final.mp4").exists():' 'if True:' $GT "nightly: a removed final.mp4 on a second run"
m $R " AND slug NOT GLOB 'STAGE-*'" "" $GT "reconcile leaves STAGE- items to stage.sh"
m $N "date(updated_at, 'localtime', '+7 days')" "date(updated_at, '+7 days')" $GT "nightly: the scheduling date is local"
m bin/install-timers.sh '  exit
fi' '  :
fi' $GT "install-timers: --list installs nothing"
m systemd/sv-advance.timer 'OnCalendar=*-*-* 23:00' '' $GT "advance timer runs at 23:00"
m systemd/sv-nightly.service 'ExecStart=@REPO@/bin/stage.sh nightly.py' 'ExecStart=@REPO@/bin/nightly.py' $GT "nightly runs through stage.sh"
m systemd/sv-opportunities.service 'ExecStart=@REPO@/bin/stage.sh feed-opportunities.sh' 'ExecStart=@REPO@/bin/feed-opportunities.sh' $GT "Opportunities run through stage.sh"

# --- wait-ci.sh
m bin/wait-ci.sh 'gh run list --commit "$sha"' 'gh run list' tests/wait_ci_test.sh "wait-ci: runs listed by commit"
m bin/wait-ci.sh 'exec gh run watch "$id" --exit-status' 'exec gh run watch "$id"' tests/wait_ci_test.sh "wait-ci: run's result is the exit code"
m bin/wait-ci.sh '[ -z "$id" ] || exec' '[ -n "$id" ] || exec' tests/wait_ci_test.sh "wait-ci: retries until the run appears"
m bin/wait-ci.sh 'exit 1' 'exit 0' tests/wait_ci_test.sh "wait-ci: no run fails"

# --- #40 an Opportunity cites its Cluster's sources
m $L 'for r in (own, *mates)' 'for r in (own,)' $T "#40: proof counts the Cluster's sources"
m $L 'for r in (own, *mates)' 'for r in (own,)' $ST "#40: Gate 1 counts the Cluster's sources"
m $SC 'rec["source_urls"] = cluster_sources(db, row["opp_id"])' 'rec["source_urls"] = rec["source_urls"]' $ST "#40: the writer sees the Cluster's sources"
m $F '"## Sources", *(f"- {u}" for u in cluster_sources(db, row["opp_id"]))' '"## Sources", *(f"- {u}" for u in rec["source_urls"])' $T "#40: the pending file lists the Cluster's sources"
m $F '({u})" for u in cluster_sources(db, row["opp_id"]))' '({u})" for u in rec["source_urls"])' $T "#40: the note links the Cluster's sources"

m $V 'if VOICE["provider"] == "kokoro":' 'if False:' $VT "voice: Kokoro by choice never asks vidIQ"
# --- first build: entries from a chat and from arXiv, model calls, README sources, the LangGraph run
E=lib/entries.py P=bin/papers.py M=lib/model_call.py U=bin/run.py ET=tests/python_test.sh MT=tests/model_call_test.sh UT=tests/run_test.sh
m $E 'if len({domain(u) for u in loaded}) < 2:' 'if not loaded:' $ET "entries: 2 domains or no story"
m $E 're.fullmatch(r"https://[^\s\"\\<>/?#@]+([/?#][^\s\"\\<>]*)?", url)' 'True' $ET "entries: only plain https links"
m $E '/?#@]+(' '/?#]+(' $ET "entries: no link with a user name or password"
m $E 'isinstance(url, str) and (pages' '(pages' $ET "entries: a link that is no string is left out"
m $E 'fcntl.flock(lock, fcntl.LOCK_EX)' 'pass' $ET "entries: one import at a time"
m $E 're.sub(r"//[^/]*@", "//", str(url))' 'str(url)' $ET "entries: no password in the log"
m $L '    try:
        u = urllib.parse.urlsplit(url)
        if not u.hostname' '    u = urllib.parse.urlsplit(url)
    try:
        if not u.hostname' $ET "public_ip: a bad host is refused, not a crash"
m $E 'pin=ip)) or None' 'pin=None)) or None' $ET "entries: requests pinned to the checked address"
m $E 'if key not in have:' 'if True:' $ET "entries: a page added once"
m $E 'min([0, *(e["id"]' 'max([0, *(e["id"]' $ET "entries: ids below 0"
m $P 'if canonical(url) in seen:' 'if False:' $ET "papers: a seen paper is not read again"
m $P 'if m[1].lower() not in ("arxiv", "brucemiller"):' 'if True:' $ET "papers: arXiv's own repo is not the paper's"
m $P 'if len({url.lower() for url, _, _ in found}) != 1:' 'if not found:' $ET "papers: a full text with two repos names none"
m $P 'body = re.split(r"<section\b[^>]*\bltx_bibliography\b", body)[0]' 'pass' $ET "papers: a repo in the references is not the paper's"
m $P 'return url if named or any(' 'return url if True or any(' $ET "papers: a tool the paper only uses is not its repo"
m $P 'r"[^.]*\b(available|' 'r"|\b(available|' $ET "papers: a dataset or tool that is available is not its code"
m $P '(?![\w-])", title' '", title' $ET "papers: the title starts with the repo's whole name"
m $P 're.fullmatch(r"[\w./-]+", str(i.get("id", "")))' 'True' $ET "papers: only plain arXiv ids"
m $P '"RADAR_HOME": str(home)' '"RADAR_HOME": str(STATE / "radar")' $ET "papers: its own radar state each day"
m $P 'key=lambda i: -i["score"]' 'key=lambda i: i["score"]' $ET "papers: best score first"
m $M 'code = code or 1' 'pass' $MT "sv-claude: an error reply fails"
m $M 'raw = (str(got.get("result") or "") + "\n").encode()' 'pass' $MT "sv-claude: prints the reply's text only"
m $M '    except Exception as e:' '    except ZeroDivisionError as e:' $MT "sv-claude: a failed log doesn't fail the call"
m $M 'if DB.exists():' 'if True:' $MT "sv-claude: a call creates no state database"
m $M 'sys.exit(code)' 'sys.exit(0)' $MT "sv-claude: the CLI's exit code kept"
m $SC 'if repo else []) + [url]' 'if False else []) + [url]' $MT "judge: a repo's README is its source"
m $SC '<[/!a-zA-Z][^>]*>' '<[^>]*>' $MT "judge: < in a README is text"
m $U 'fcntl.LOCK_EX | fcntl.LOCK_NB' 'fcntl.LOCK_SH | fcntl.LOCK_NB' $UT "run: one run at a time"
m $U ', pass_fds=(lock,)' '' $UT "run: a killed run's step keeps the lock"
m $U 'place(v) != run.get("before")' 'True' $UT "run: a step that moves nothing stops the run"
m $U '            if due(v) != name:' '            if False:' $UT "run: a finished step is not repeated after a kill"
m $U '{"unfiled": stage("reconcile") != 0}' '{"unfiled": stage("reconcile") == 99}' $UT "run: a failed reconcile stops the run"
m $U ',
         "assembled": "a fix by hand: no step takes a Video in this state"' '' $UT "run: a state no step takes is said"
m $U 'Command(resume=True) if at.interrupts else None' 'None' $UT "run: goes on from where it stopped"

# --- mutations.sh itself
m $I "grep '^m ' || true" "grep '^xm ' || true" $I 'mutations.sh: no check after exit $bad'

# --- #42 the writer cites every Claim
m prompts/script.md '`claims`: every Claim,' '`claims`: each Claim the narration states,' $I "writer told to cite every Claim"

# --- #44 the hook is voiced, checked and captioned
m $L "return f\"{script['hook']} {script['narration']}\"" "return script['narration']" $VT "voice_text has the hook"
m $A 'voice_text(json.loads(r["script"])) == lines[1]' 'json.loads(r["script"]).get("narration") == lines[1]' $I "voice gate takes the hook"
m $V 'voice_one(db, slug, voice_text(json.loads(row["script"])))' 'voice_one(db, slug, json.loads(row["script"])["narration"])' $VT "voice says the hook"
m $K 'differences(voice_text(script), words)' 'differences(script["narration"], words)' $KT "check hears the hook"
m $X 'captions(voice_text(script),' 'captions(script["narration"],' $XT "captions carry the hook"
m $X 'given == " ".join(voice_text(script).split())' 'given == " ".join(script["narration"].split())' $XT "caption check has the hook"
exit $bad
