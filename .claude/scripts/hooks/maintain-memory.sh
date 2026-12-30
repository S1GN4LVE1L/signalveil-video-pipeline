#!/bin/bash
# SessionStart: create runtime directories, trim the usage log, remove old runtime files.
# It never moves or rewrites memory notes, facts.md or issues.md.
set -uo pipefail

[ -z "${CLAUDE_PROJECT_DIR:-}" ] && exit 0

CLAUDE_DIR="$CLAUDE_PROJECT_DIR/.claude"
MEMORY_DIR="$CLAUDE_DIR/memory"
SESSIONS_DIR="$MEMORY_DIR/sessions"
LOG_FILE="$MEMORY_DIR/usage.jsonl"
ERR_LOG="$MEMORY_DIR/.hook-errors.log"

MAX_LOG_LINES=${MEMORY_MAX_LOG_LINES:-500}
SESSION_RETENTION_DAYS=${MEMORY_SESSION_DAYS:-60}

trap 'echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] ERROR in $(basename "$0"):$LINENO" >> "$ERR_LOG" 2>/dev/null; exit 0' ERR

mkdir -p "$SESSIONS_DIR" "$MEMORY_DIR/decisions" "$CLAUDE_DIR"/output/{contracts,qa,plans,reviews,state}

if [ -f "$LOG_FILE" ]; then
    LINE_COUNT=$(wc -l < "$LOG_FILE")
    if [ "$LINE_COUNT" -gt "$MAX_LOG_LINES" ]; then
        tail -n "$MAX_LOG_LINES" "$LOG_FILE" > "$LOG_FILE.tmp" && mv "$LOG_FILE.tmp" "$LOG_FILE"
    fi
fi

find "$SESSIONS_DIR" -maxdepth 1 -name "*.md" -mtime +"$SESSION_RETENTION_DAYS" -delete 2>/dev/null

# Plans and reviews older than 7 days.
for subdir in plans reviews; do
    find "$CLAUDE_DIR/output/$subdir" -name "*.md" -mtime +7 -delete 2>/dev/null
done

exit 0
