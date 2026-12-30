---
name: "api-docs"
description: "Documents bin/ command contracts and schemas/*.schema.json"
triggers: [documentation, api docs, contract, command contract, документация, контракт]
modes: [sequential]
capture: none
user_prompts: true
error_routing:
  agent_error: stop
phases:
  - id: 1
    name: SCAN
    needs: []
    gate: silent
    agent: lead
  - id: 2
    name: GENERATE
    needs: [1]
    gate: silent
agents:
  "{lang}-developer":
    phases: [2]
    input: [command list, source code, "schemas/*.schema.json"]
    output: "contracts/{task-slug}.md"
---

This repo has no HTTP API. A contract describes a `bin/` command or a JSON schema.
`contracts/` is under `.claude/output/`.

### [sequential]

# Phase 1: SCAN (lead, inline)
List the commands in `bin/` and the files in `schemas/` that the task covers. Pick the language that owns them (`python` for `bin/`, `lib/` and `schemas/`). Put the list in the phase 2 input.

# Phase 2: GENERATE
Agent(.claude/agents/{lang}-developer.md, subagent_type: "general-purpose"):
  Input: command list from phase 1, each command's docstring and code, `schemas/*.schema.json`, `lib/svdb.py`
  Output: `.claude/output/contracts/{task-slug}.md`
  Constraint: read-only for the repo; writes only the output file
  Return: summary (commands and schemas covered, mismatches between docstring and code)

Each command contract has: usage and args, env vars, start state and end state, tables and files written, exit codes, Attention slugs, spend. Each schema has: required fields, limits, which command checks it.
