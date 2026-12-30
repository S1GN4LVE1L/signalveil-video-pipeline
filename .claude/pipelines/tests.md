---
name: "tests"
description: "Write tests and mutation checks for existing code"
triggers: [tests, test, coverage, unit test, mutation check, тесты, покрытие]
modes: [sequential, team]
capture: partial
user_prompts: true
error_routing:
  test_fail: {max_retries: 2, action: stop}
  review_block: retry_current
phases:
  - id: 1
    name: ANALYZE
    needs: []
    gate: review
    artifact: "plans/{task-slug}.md"
  - id: 2
    name: GENERATE
    needs: [1]
    gate: silent
  - id: 3
    name: VERIFY
    needs: [2]
    gate: silent
  - id: 4
    name: REVIEW
    needs: [3]
    gate: confirm
    artifact: "reviews/{task-slug}-tests-{lang}.md"
agents:
  analyst:
    phases: [1]
    input: [target files, memory/facts.md, tests/mutations.sh]
    output: "plans/{task-slug}.md"
  "{lang}-test-developer":
    phases: [2, 3]
    input: ["plans/{task-slug}.md", skills/testing/SKILL.md]
    output: test files
    notify: "{lang}-reviewer"
  "{lang}-reviewer":
    phases: [4]
    after: "{lang}-test-developer"
    input: [git diff, CODING_STANDARDS.md]
    output: "reviews/{task-slug}-tests-{lang}.md"
    notify: lead
    on_block:
      target: "{lang}-test-developer"
      max_retries: 2
---

Run the per-language phases only for the languages under test.
`plans/` and `reviews/` are under `.claude/output/`. `memory/` and `skills/` are under `.claude/`. Other paths start at the repo root.

VERIFY runs the changed `tests/*_test.sh`, then `tests/mutations.sh` on a commit that holds the change. If nothing may be committed, report the mutation checks as not run.

### [team]

# Phase 1: ANALYZE
Agent(name="analyst")
  → SendMessage(to="main", summary="done", message="done + plan path")
Gate: review

# Phase 2-3: GENERATE + VERIFY, then Phase 4: REVIEW (per language)
Agent(name="{lang}-test-developer")
Agent(name="{lang}-reviewer")
  {lang}-test-developer → SendMessage(to="{lang}-reviewer", summary="done", message="done + test files + results")
  {lang}-reviewer: BLOCK → SendMessage(to="{lang}-test-developer", summary="fix", message="fix + comments")
                   PASS → SendMessage(to="main", summary="verdict", message="verdict + review path")
Gate: confirm
