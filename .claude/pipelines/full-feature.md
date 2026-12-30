---
name: "full-feature"
description: "Full cycle of a feature: analysis, plan, migration, code, tests, review, command contracts, QA"
triggers: [full cycle, end to end, full feature, feature, полный цикл, от начала до конца, фулл]
modes: [sequential, team]
capture: full
user_prompts: true
error_routing:
  test_fail: {max_retries: 2, action: stop}
  review_block: retry_current
phases:
  - id: 1
    name: ANALYSIS
    needs: []
    gate: review
    artifact: "plans/{task-slug}-spec.md"
  - id: 2
    name: ARCHITECTURE
    needs: [1]
    gate: review
    artifact: "plans/{task-slug}-{lang}.md"
  - id: 3
    name: STORAGE
    needs: [2]
    condition: has_db
    gate: silent
  - id: 4
    name: CODE
    needs: [2, 3]
    gate: silent
  - id: 5
    name: TESTS
    needs: [4]
    gate: silent
  - id: 6
    name: REVIEW
    needs: [5]
    gate: confirm
    artifact: "reviews/{task-slug}-{lang}.md"
  - id: 7
    name: API_DOCS
    needs: [6]
    condition: has_api_endpoints
    gate: silent
  - id: 8
    name: QA_DOCS
    needs: [7]
    condition: has_api_endpoints
    gate: silent
agents:
  analyst:
    phases: [1]
    input: [description, memory/facts.md, memory/decisions/, docs/adr/, "sql/*.sql"]
    output: "plans/{task-slug}-spec.md"
  "{lang}-architect":
    phases: [2]
    input: ["plans/{task-slug}-spec.md", skills/architecture/SKILL.md]
    output: "plans/{task-slug}-{lang}.md"
  storage-architect:
    phases: [3]
    condition: has_db
    input: ["plans/{task-slug}-{lang}.md", skills/storage/SKILL.md, "sql/*.sql"]
    output: "sql/NNN_*.sql"
  "{lang}-developer":
    phases: [4, 7]
    input: ["plans/{task-slug}-{lang}.md", skills/code-style/SKILL.md]
    output: "plans/{task-slug}-impl-{lang}.md"
    notify: "{lang}-test-developer"
  "{lang}-test-developer":
    phases: [5]
    after: "{lang}-developer"
    input: ["plans/{task-slug}-impl-{lang}.md", skills/testing/SKILL.md]
    output: "plans/{task-slug}-tests-{lang}.md"
    notify: "{lang}-reviewer"
  "{lang}-reviewer":
    phases: [6]
    after: "{lang}-test-developer"
    input: [git diff, CODING_STANDARDS.md, skills/code-style/SKILL.md]
    output: "reviews/{task-slug}-{lang}.md"
    notify: lead
    on_block:
      target: "{lang}-developer"
      max_retries: 2
  qa-engineer:
    phases: [8]
    condition: has_api_endpoints
    input: ["contracts/{task-slug}.md", source code]
    output: "qa/{task-slug}-checklist.md"
---

Run the per-language phases only for the languages the task touches.
`plans/`, `reviews/`, `contracts/` and `qa/` are under `.claude/output/`. `memory/` and `skills/` are under `.claude/`. Other paths start at the repo root.

STORAGE writes the next free `sql/NNN_name.sql`. `svdb.connect()` in `lib/svdb.py` applies it. With no schema change the phase writes nothing and says so.
Phases 7 and 8 are skipped while `.claude/memory/facts.md` says `api: none`. Run `api-docs` or `qa-docs` on their own for command contracts.

### [team]

# Phase 1: ANALYSIS
Agent(name="analyst")
  → SendMessage(to="main", summary="done + spec path", message="done + spec path")
Gate: review

# Phase 2: ARCHITECTURE
Agent(name="{lang}-architect")
  → SendMessage(to="main", summary="done + plan path", message="done + plan path")
Gate: review

# Phase 3: STORAGE (if has_db)
Agent(name="storage-architect")
  → SendMessage(to="main", summary="done + migration path", message="done + migration path, or no schema change")
Gate: silent

# Phase 4-6: CODE → TESTS → REVIEW (per language)
Agent(name="{lang}-developer")
Agent(name="{lang}-test-developer")
Agent(name="{lang}-reviewer")
  {lang}-developer → SendMessage(to="{lang}-test-developer", summary="done + impl path", message="done + impl path")
  {lang}-test-developer → SendMessage(to="{lang}-reviewer", summary="done + tests path", message="done + tests path")
  {lang}-reviewer: BLOCK → SendMessage(to="{lang}-developer", summary="fix + comments", message="fix + comments")
                   PASS → SendMessage(to="main", summary="verdict + review path", message="verdict + review path")
Gate: confirm

# Phase 7: API_DOCS (if has_api_endpoints, reuses {lang}-developer)
# The developer from phase 4 is reused through SendMessage, so its context is kept.
  Lead → SendMessage(to="{lang}-developer", summary="Phase 7: API_DOCS", message="Phase 7: API_DOCS. Write the command contracts.")
  {lang}-developer → SendMessage(to="main", summary="done + contracts path", message="done + contracts path")
Gate: silent

# Phase 8: QA_DOCS (if has_api_endpoints)
# The lead spawns qa-engineer after the phase 7 gate.
Agent(name="qa-engineer")
  → SendMessage(to="main", summary="done + checklist path", message="done + checklist path")
Gate: silent
