---
name: "review"
description: "Review existing code or a diff"
triggers: [review, check, look at the code, ревью, проверь, посмотри код]
modes: [sequential]
capture: review
user_prompts: true
error_routing:
  agent_error: stop
phases:
  - id: 1
    name: REVIEW
    needs: []
    gate: silent
  - id: 2
    name: REPORT
    needs: [1]
    gate: confirm
    artifact: "reviews/{task-slug}-report.md"
    agent: lead
agents:
  "{lang}-reviewer":
    phases: [1]
    input: [diff or files, CODING_STANDARDS.md, skills/code-style/SKILL.md]
    output: "reviews/{task-slug}-{lang}.md"
---

Run the reviewer only for the languages in the diff.
`reviews/` is under `.claude/output/`. `skills/` is under `.claude/`. Other paths start at the repo root.

REPORT: the lead merges the per-language reviews into one table, sorted BLOCK, WARN, INFO. The report ends with `## Verdict: BLOCK` if any review blocks, else `## Verdict: PASS`.
