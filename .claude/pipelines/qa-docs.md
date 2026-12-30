---
name: "qa-docs"
description: "QA checklists and smoke checks for the bin/ commands"
triggers: [checklist, QA, smoke test, чеклист]
modes: [sequential]
capture: none
user_prompts: true
error_routing:
  agent_error: stop
phases:
  - id: 1
    name: INPUT
    needs: []
    gate: silent
    agent: lead
  - id: 2
    name: CHECKLIST
    needs: [1]
    gate: silent
  - id: 3
    name: AUTOMATION
    needs: [2]
    gate: silent
agents:
  qa-engineer:
    phases: [2, 3]
    input: ["contracts/{task-slug}.md", source code]
    output: "qa/{task-slug}-checklist.md"
---

`contracts/` and `qa/` are under `.claude/output/`.

### [sequential]

# Phase 1: INPUT (lead, inline)
Name the commands or feature to check. Use a contract from `.claude/output/contracts/` if one exists, else the source files.

# Phase 2: CHECKLIST
Agent(.claude/agents/qa-engineer.md, subagent_type: "general-purpose"):
  Input: paths from phase 1, `tests/*_test.sh`, `.claude/skills/testing/SKILL.md`
  Output: `.claude/output/qa/{task-slug}-checklist.md`
  Constraint: read-only for the repo; writes only the output file
  Return: summary (case count, commands covered, cases with no test)

# Phase 3: AUTOMATION
Agent(.claude/agents/qa-engineer.md, subagent_type: "general-purpose"):
  Input: `.claude/output/qa/{task-slug}-checklist.md`, source code
  Output: `.claude/output/qa/{task-slug}-smoke.md`
  Constraint: read-only for the repo; writes only the output file
  Return: summary (smoke commands, mutation lines still missing)
