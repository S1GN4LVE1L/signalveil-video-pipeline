---
name: "brainstorm"
description: "Looks at an idea from several angles and helps the Founder decide"
triggers: [discuss, idea, brainstorm, options, approach, what is the best way, think through, suggest, обсудим, идея, брейншторм, побрейнштормим, как лучше, варианты, подход, продумать, предложи]
modes: [sequential, team]
capture: partial
user_prompts: true
phases:
  - id: 1
    name: FRAME
    needs: []
    gate: review
    artifact: "plans/{task-slug}-frame.md"
  - id: 2
    name: PERSPECTIVES
    needs: [1]
    gate: review
    artifact: "plans/{task-slug}-options.md"
  - id: 3
    name: DECISION
    needs: [2]
    gate: confirm
    agent: lead
agents:
  analyst:
    phases: [1, 2]
    input: [description, memory/facts.md, memory/decisions/, docs/adr/]
    output: "plans/{task-slug}-frame.md"
  "{lang}-architect":
    phases: [2]
    after: [analyst, storage-architect, devops]
    input: ["plans/{task-slug}-frame.md"]
    output: "plans/{task-slug}-options.md"
    notify: lead
  storage-architect:
    phases: [2]
    condition: has_storage
    input: ["plans/{task-slug}-frame.md"]
    notify: "{lang}-architect"
  devops:
    phases: [2]
    condition: has_devops_agent
    input: ["plans/{task-slug}-frame.md"]
    notify: "{lang}-architect"
---

`plans/` is under `.claude/output/`. `memory/` is under `.claude/`. With two languages, run one architect for the language the idea touches most, unless it touches both equally.

### [sequential]

# Phase 1: FRAME
Agent(.claude/agents/analyst.md, subagent_type: "general-purpose"):
  Input: the idea, `.claude/memory/facts.md`, `.claude/memory/decisions/`, `docs/adr/`
  Output: `.claude/output/plans/{task-slug}-frame.md`
  Constraint: read-only for the repo; writes only the output file
  Return: summary (the question, limits, open points)

# Phase 2: PERSPECTIVES
Run storage-architect (if has_storage) and devops (if has_devops_agent) in parallel, then the architect.
Agent(.claude/agents/storage-architect.md, subagent_type: "general-purpose"):
  Input: `.claude/output/plans/{task-slug}-frame.md`
  Output: the reply only, no file
  Constraint: read-only, no migration during a brainstorm
  Return: summary (storage view: cost, risk)
Agent(.claude/agents/devops.md, subagent_type: "general-purpose"):
  Input: `.claude/output/plans/{task-slug}-frame.md`
  Output: the reply only, no file
  Constraint: read-only
  Return: summary (schedule, CI and host view)
Agent(.claude/agents/{lang}-architect.md, subagent_type: "general-purpose"):
  Input: the frame file and the summaries above
  Output: `.claude/output/plans/{task-slug}-options.md`
  Constraint: read-only for the repo; writes only the output file
  Return: summary (2 or 3 options, trade-offs, one recommendation)

# Phase 3: DECISION (lead, inline)
The lead combines the results and states the decision. A lasting decision is proposed as an ADR for `docs/adr/`.

### [team]

# Phase 1: FRAME
Agent(name="analyst")
  → SendMessage(to="main", summary="done + frame path", message="done + frame path")
Gate: review
# analyst is reused in phase 2 through SendMessage, so its context is kept

# Phase 2: PERSPECTIVES (parallel)
SendMessage(to="analyst", summary="phase 2 perspectives", message="Phase 2: PERSPECTIVES. Give a view on the frame and send it to {lang}-architect")
# if .claude/agents/storage-architect.md exists and has_storage
Agent(name="storage-architect")
# if .claude/agents/devops.md exists
Agent(name="devops")
Agent(name="{lang}-architect")
  # after chain: the architect waits only for agents that were spawned.
  # An agent not spawned (condition false) is removed from the after list.
  analyst → SendMessage(to="{lang}-architect", summary="perspective", message="perspective")
  storage-architect (if spawned) → SendMessage(to="{lang}-architect", summary="perspective", message="perspective")
  devops (if spawned) → SendMessage(to="{lang}-architect", summary="perspective", message="perspective")
  {lang}-architect: combine all views → SendMessage(to="main", summary="options path", message="options path")
Gate: review

# Phase 3: DECISION (lead inline)
# The lead combines the results and states the decision.
Gate: confirm
