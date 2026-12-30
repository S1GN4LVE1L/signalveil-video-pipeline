#!/bin/bash
# Checks the generated .claude/ tree. Exit 1 on a missing file, a leftover
# {UPPERCASE} placeholder in agents/skills/pipelines, or bad frontmatter.

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-.}"
C="$PROJECT_DIR/.claude"
LANGS="python typescript"
EXIT_CODE=0

err() { echo "[ERR] $1"; EXIT_CODE=1; }
miss() { echo "[MISS] $1"; EXIT_CODE=1; }

# Frontmatter: first line ---, a closing ---, non-empty name and description.
check_frontmatter() {
    awk '
        NR == 1 { if ($0 != "---") exit; next }
        $0 == "---" { closed = 1; exit }
        /^name:[ \t]*[^ \t]/ { name = 1 }
        /^description:[ \t]*[^ \t]/ { desc = 1 }
        END { exit !(closed && name && desc) }
    ' "$1" || err "bad frontmatter: ${1#"$PROJECT_DIR"/}"
}

# Agent names listed under the frontmatter key "agents:" of a pipeline.
pipeline_agents() {
    awk '
        NR == 1 { next }
        $0 == "---" { exit }
        /^agents:/ { inside = 1; next }
        inside && /^[^ #]/ { inside = 0 }
        inside && /^  [^ #-][^:]*:/ { sub(/^  /, ""); sub(/:.*/, ""); gsub(/["\047]/, ""); print }
    ' "$1"
}

echo "=== Directories ==="
for dir in agents skills pipelines scripts/hooks memory input; do
    if [ -d "$C/$dir" ]; then echo "[OK] .claude/$dir/"; else miss ".claude/$dir/"; fi
done
# Git does not keep empty directories. maintain-memory.sh creates these.
for dir in memory/sessions memory/decisions output/contracts output/qa output/plans output/reviews output/state; do
    if [ -d "$C/$dir" ]; then echo "[OK] .claude/$dir/"; else echo "[WARN] .claude/$dir/ (created at session start)"; fi
done

echo ""
echo "=== Required files ==="
for f in settings.json \
    scripts/hooks/track-agent.sh scripts/hooks/maintain-memory.sh \
    memory/facts.md memory/patterns.md memory/issues.md \
    input/tasks/TEMPLATE.md input/plans/TEMPLATE.md \
    skills/code-style/SKILL.md skills/architecture/SKILL.md skills/storage/SKILL.md \
    skills/testing/SKILL.md skills/memory/SKILL.md skills/pipeline/SKILL.md skills/p/SKILL.md; do
    if [ -f "$C/$f" ]; then echo "[OK] $f"; else miss "$f"; fi
done

echo ""
echo "=== Frontmatter ==="
for kind in agents pipelines; do
    count=0
    for f in "$C/$kind"/*.md; do
        [ -f "$f" ] || continue
        count=$((count + 1))
        check_frontmatter "$f"
    done
    if [ "$count" -eq 0 ]; then miss "no files in .claude/$kind/"; else echo "$kind: $count checked"; fi
done
for f in "$C"/skills/*/SKILL.md; do
    [ -f "$f" ] && check_frontmatter "$f"
done
if [ -f "$C/skills/pipeline/SKILL.md" ]; then
    head -8 "$C/skills/pipeline/SKILL.md" | grep -q "^user-invocable: true" || err "skills/pipeline/SKILL.md: missing user-invocable: true"
fi

echo ""
echo "=== Pipeline agents ==="
for f in "$C"/pipelines/*.md; do
    [ -f "$f" ] || continue
    while IFS= read -r agent; do
        if [[ "$agent" == *"{lang}"* ]]; then
            names=""
            for lang in $LANGS; do names="$names ${agent//\{lang\}/$lang}"; done
        else
            names="$agent"
        fi
        for name in $names; do
            [ -f "$C/agents/$name.md" ] || miss "agents/$name.md (named in pipelines/$(basename "$f"))"
        done
    done < <(pipeline_agents "$f")
done

echo ""
echo "=== Placeholders ==="
for dir in agents skills pipelines; do
    [ -d "$C/$dir" ] || continue
    # ${VAR} is shell syntax, so a brace after $ is skipped.
    while IFS= read -r hit; do
        err "placeholder: ${hit#"$PROJECT_DIR"/}"
    done < <(grep -rnE '(^|[^$])\{([A-Z][A-Z0-9_]*(:[a-z]+)?|Lang)\}' "$C/$dir")
done

echo ""
echo "=== Hooks ==="
for f in "$C"/scripts/hooks/*.sh; do
    [ -f "$f" ] || continue
    [ -x "$f" ] || echo "[WARN] $(basename "$f") is not executable"
    if bash -n "$f"; then echo "[OK] $(basename "$f") syntax"; else err "$(basename "$f") syntax"; fi
done

echo ""
echo "=== Settings ==="
if [ -f "$C/settings.json" ]; then
    if ! command -v jq >/dev/null 2>&1; then
        echo "[WARN] jq not found, settings.json not parsed"
    elif jq empty "$C/settings.json" 2>/dev/null; then
        echo "[OK] settings.json is valid JSON"
    else
        err "settings.json is invalid JSON"
    fi
fi

echo ""
echo "=== CLAUDE.md ==="
if [ -f "$PROJECT_DIR/CLAUDE.md" ]; then
    grep -q "/pipeline" "$PROJECT_DIR/CLAUDE.md" || err "CLAUDE.md has no /pipeline reference"
    for section in "## Agents" "## Skills" "## Pipelines"; do
        if grep -q "^$section" "$PROJECT_DIR/CLAUDE.md"; then echo "[OK] $section"; else echo "[WARN] missing $section"; fi
    done
else
    miss "CLAUDE.md"
fi

echo ""
echo "=== Bootstrap cache ==="
if [ -d "$C/.cache" ]; then echo "[WARN] .claude/.cache/ exists (bootstrap not finished?)"; else echo "[OK] no cache"; fi

echo ""
if [ "$EXIT_CODE" -eq 0 ]; then echo "RESULT: PASS"; else echo "RESULT: FAIL"; fi
exit $EXIT_CODE
