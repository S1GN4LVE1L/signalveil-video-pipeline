---
name: "fix-code"
description: "Diagnose a bug, fix it and add a regression test"
triggers: [bug, error, fix, broken, not working, regression, баг, ошибка, не работает, сломалось]
modes: [sequential, team]
capture: partial
user_prompts: true
error_routing:
  test_fail: {max_retries: 2, action: stop}
  review_block: retry_current
phases:
  - id: 1
    name: DIAGNOSIS
    needs: []
    gate: review
    artifact: "plans/{task-slug}.md"
  - id: 2
    name: FIX
    needs: [1]
    gate: silent
  - id: 3
    name: TESTS
    needs: [2]
    gate: silent
  - id: 4
    name: REVIEW
    needs: [3]
    gate: confirm
    artifact: "reviews/{task-slug}-{lang}.md"
agents:
  analyst:
    phases: [1]
    input: [description, memory/facts.md, memory/issues.md, "sql/*.sql"]
    output: "plans/{task-slug}.md"
  "{lang}-developer":
    phases: [2]
    input: ["plans/{task-slug}.md", skills/code-style/SKILL.md]
    output: fixed files
    notify: "{lang}-test-developer"
  "{lang}-test-developer":
    phases: [3]
    after: "{lang}-developer"
    input: [fixed files, bug description, skills/testing/SKILL.md]
    output: regression test
    notify: "{lang}-reviewer"
  "{lang}-reviewer":
    phases: [4]
    after: "{lang}-test-developer"
    input: [git diff, CODING_STANDARDS.md]
    output: "reviews/{task-slug}-{lang}.md"
    notify: lead
    on_block:
      target: "{lang}-developer"
      max_retries: 2
---

Run the per-language phases only for the languages the bug touches.
`plans/` and `reviews/` are under `.claude/output/`. `memory/` and `skills/` are under `.claude/`. Other paths start at the repo root.

The regression test must fail without the fix. A fix that adds a guard also adds its `m` line in `tests/mutations.sh`.

### [team]

# Phase 1: DIAGNOSIS
Agent(name="analyst")
  → SendMessage(to="main", summary="done + diagnosis path", message="done + diagnosis path")
Gate: review

# Phase 2-4: FIX → TESTS → REVIEW (per language)
Agent(name="{lang}-developer")
Agent(name="{lang}-test-developer")
Agent(name="{lang}-reviewer")
  {lang}-developer → SendMessage(to="{lang}-test-developer", summary="done", message="done + fixed files")
  {lang}-test-developer → SendMessage(to="{lang}-reviewer", summary="done", message="done + test files")
  {lang}-reviewer: BLOCK → SendMessage(to="{lang}-developer", summary="fix + comments", message="fix + comments")
                   PASS → SendMessage(to="main", summary="verdict", message="verdict + review path")
Gate: confirm
