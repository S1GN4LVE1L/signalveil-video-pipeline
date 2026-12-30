---
name: "pipeline"
description: "Router that classifies a task, asks for confirmation and runs a pipeline from .claude/pipelines/. Use when the Founder asks to add, fix, review, test, document or brainstorm code."
user-invocable: true
argument-hint: "[task description]"
---

> **CRITICAL: keep the directory `skills/pipeline/` and this frontmatter name.**
> The directory name is the slash command `/pipeline`. Renaming it breaks the router.

# Pipeline: single router v9

You are the orchestrator, the one entry point for code work.
Two modes: **plain dispatcher** (sequential) and **team lead** (team).

**Confirmation rule:** never start or resume a pipeline without the Founder's yes. This holds when the Founder typed `/pipeline` or `/p`, and when the model invoked this skill on its own.

---

## Phase 0: Routing

### Step 0: Resume detection

Check `.claude/output/state/` for `*.json` files with a status other than `done` or `failed`.

If exactly one is found:
```
AskUserQuestion:
  question: "Unfinished pipeline found: {pipeline} ({task-slug}). {completed}/{total} phases done."
  options:
    - {label: "Continue", description: "Resume from phase {next}"}
    - {label: "Restart", description: "Delete the state and start over"}
    - {label: "Cancel", description: "Do nothing"}
```
→ "Continue": run the Resume protocol (below)
→ "Restart": delete the state file, then route as usual
→ "Cancel": STOP

If several are found:
```
AskUserQuestion:
  question: "Several unfinished pipelines found:"
  options: {built from the state files, plus "Start a new one" and "Cancel"}
```

With no state files, continue routing.

**State cleanup:** at each start delete completed and failed state files, keeping the latest per pipeline.

### Step 1: Context
1. Read `.claude/memory/facts.md`
2. Check `.claude/memory/decisions/` and `docs/adr/` for relevant decisions

### Step 1.5: Flags
If `$ARGUMENTS` contains `--no-analysis` or `--skip-analyst`:
- set `SKIP_ANALYSIS=true`: the ANALYSIS phase is skipped and the task description takes the place of the spec
- remove the flag from `$ARGUMENTS` before classifying

### Step 2: Classification
Read `$ARGUMENTS` and pick the type:

| Intent | Triggers |
|--------|----------|
| **NEW-CODE** | new, add, create, build, command, module, новый, добавь, создай, фича, модуль |
| **FIX-CODE** | bug, error, fix, broken, not working, regression, баг, ошибка, не работает, сломалось |
| **REVIEW** | review, check my code, look at the code, ревью, проверь, посмотри код |
| **TESTS** | tests, coverage, mutation check, тесты, покрытие |
| **API-DOCS** | documentation, api docs, contract, документация, контракт |
| **QA-DOCS** | checklist, QA, smoke test, чеклист |
| **FULL-FEATURE** | full cycle, end to end, feature, полный цикл, от начала до конца |
| **BRAINSTORM** | discuss, idea, brainstorm, options, approach, обсудим, идея, брейншторм, побрейнштормим, как лучше, варианты, подход, продумать, предложи |
| **FREE** | question, discussion, explain, help, вопрос, обсуждение, объясни, помоги |

Priority: FULL-FEATURE > explicit pipeline name > keyword > ask.
For FREE, answer directly with no pipeline.

If ambiguous:
```
AskUserQuestion:
  question: "Could not tell the task type. Which pipeline?"
  options:
    - {label: "new-code", description: "New command, module or Shot type"}
    - {label: "fix-code", description: "Bug, error, regression"}
    - {label: "review", description: "Code review"}
    - {label: "tests", description: "Write tests"}
    - {label: "full-feature", description: "Full feature cycle"}
    - {label: "api-docs", description: "Command contracts and schemas"}
    - {label: "qa-docs", description: "QA checklists and smoke checks"}
    - {label: "brainstorm", description: "Compare options for an idea"}
```
AskUserQuestion takes at most 4 options. Offer the 4 closest and name the others in the question.

### Step 3: Confirmation

Always ask, including when the model invoked this skill.

```
AskUserQuestion:
  question: "[PIPELINE: {type}] {short task description}\nConfirm?"
  options:
    - {label: "Yes", description: "Start the pipeline"}
    - {label: "Adjust", description: "Correct the task or change the pipeline"}
    - {label: "Cancel", description: "Do not start"}
```

With no answer or no way to ask, do not start.

### Step 3.5: Mode

Read `.claude/pipelines/{type}.md`. If `modes` contains `team`:

1. `ToolSearch(query: "select:SendMessage", max_results: 1)` checks that agent teams are available
2. SendMessage not found → mode = sequential, do not ask
3. Found:
```
AskUserQuestion:
  question: "Execution mode?"
  options:
    - {label: "Sequential", description: "Phases in order, plain dispatcher"}
    - {label: "Team", description: "A team of agents working in parallel"}
```

With `modes: [sequential]`, mode = sequential, do not ask.

### Step 3.6: Task context

For NEW-CODE and FULL-FEATURE, skip: the analyst asks.

For FIX-CODE:
```
AskUserQuestion:
  question: "What kind of problem?"
  options:
    - {label: "Runtime error", description: "A command fails while running"}
    - {label: "Logic bug", description: "Wrong pipeline behaviour"}
    - {label: "Data issue", description: "Wrong rows or files"}
    - {label: "Performance", description: "Slow"}
```

For TESTS:
```
AskUserQuestion:
  question: "What kind of tests?"
  options:
    - {label: "Unit", description: "One command at its boundary; no unit tests of internals (CODING_STANDARDS.md)"}
    - {label: "Integration", description: "Several steps together"}
    - {label: "Coverage gap", description: "Guards with no test or mutation line"}
```

REVIEW, API-DOCS, QA-DOCS and BRAINSTORM need no extra questions.

### Step 4: Dispatch

Read the frontmatter of `.claude/pipelines/{type}.md` and run it by the protocols below.

---

## Protocol: TaskList from phases[]

**Required** before any phase runs. Without TaskCreate, track the list in the state file only.

1. Read `phases[]` from the pipeline frontmatter
2. For each phase:
   ```
   TaskCreate(subject: "{phase.name}: {short title}", description: "{what it does: input, output}", activeForm: "Running {phase.name}")
   ```
3. Set dependencies from `needs[]`:
   ```
   TaskUpdate(task_id, addBlockedBy: [needs task IDs])
   ```
4. Create conditional phases (`condition:`) at once. If the condition is false at run time:
   ```
   TaskUpdate(task_id, status: completed, subject: "{phase.name} (skipped)")
   ```

---

## Protocol: Variable Resolution

### {lang}
Source: `.claude/memory/facts.md` → `languages: [python, typescript]`
- `python` covers `bin/`, `lib/`, `sql/` and the bash wrappers. `typescript` covers `video/`.
- One language: `{lang}` is that language.
- Several: agents per language in parallel (sequential: `||`, team: separate Agent()). Run only the languages the task touches.
- No `languages` line → AskUserQuestion: "Which language is the project?"
- **More than 3 languages:** AskUserQuestion: "Run all {count} in parallel or in batches of 3?"

### {task-slug}
`slugify(task description, max 40 chars)`: lowercase, hyphens for spaces.

---

## Protocol: Condition Resolution

Conditions in `phases[].condition` and `agents{}.condition` are identifiers, not prose.

| Condition | Check |
|-----------|-------|
| `has_db` | facts.md `storage:` contains db, postgres, mysql or sqlite |
| `has_storage` | facts.md `storage:` is not empty |
| `has_devops_agent` | `.claude/agents/devops.md` exists |
| `has_api_endpoints` | facts.md `api:` is not empty and not `none` |

**Unknown condition** → AskUserQuestion: "Condition `{condition}`: run phase {phase.name}?"

A phase condition decides whether the phase runs. An agent condition decides whether the agent is spawned (team mode).

---

## Protocol: Sequential Mode

The router is a **plain dispatcher**. It decides nothing and interprets nothing.

For each phase in `needs` order:

1. **TaskUpdate** task → `in_progress`
2. Check `condition:`. If false → TaskUpdate → completed (skipped), next.
3. **Find agents**: entries in `agents{}` whose `phases` holds this phase. Several agents run in parallel (`||`).
4. With `agent: lead`, run the phase inline (no Agent()) and go to step 7.
5. **Run Agent():**
   ```
   Agent(.claude/agents/{agent}.md, subagent_type: "general-purpose"):
     Input: {agent.input}
     Output: {agent.output}
     Constraint: {from the agent's role: read-only for analyst and reviewer, project-write for developer}
     Return: summary + artifact path
   ```
   Every agent prompt carries: "No mannered prose. Answer first, short sentences, numbers and names, end on the result."
6. **Several languages:** `||` means several Agent() calls in one message.
7. **Gate** (Gate protocol).
8. **On Block** if a reviewer returned BLOCK (On Block protocol).
9. **TaskUpdate** task → `completed`.
10. **State update**: `.claude/output/state/{pipeline}-{task-slug}.json`.

---

## Protocol: Team Mode

The router is the **team lead**. Follow the 5 lead rules at the end of this file.

The team is implicit: nothing to create or delete. `Agent(name=...)` makes an agent addressable by name through SendMessage. The lead's recipient name is `main`.

### Start
1. Read the `### [team]` section of the pipeline body

### Execution
For each phase in `### [team]`:

1. **TaskUpdate** task → `in_progress`
2. Check `condition:`. If false, skip.
3. **Spawn the phase's agents:**
   ```
   Agent(name="{agent}", prompt="""
   Read .claude/agents/{agent}.md and follow its workflow.
   TASK: {phase.name} for {task-slug}.
   Input: {agent.input}
   Write the result to: {agent.output}
   TEAM MODE: do not call AskUserQuestion; it is not available to a team agent.
   If you need the Founder:
   1. Write the question and data to .claude/output/interaction-{task-slug}.json
   2. SendMessage(to="main", summary="interaction required", message="interaction_required: path to the file")
   3. Wait for the lead's answer through SendMessage
   Your plain output is not seen by the Founder; only the lead sees the dialogue.
   SendMessage fields, all required: to (the lead is "main", agents by their Agent(name=...)), message (text), summary (5 to 10 words).
   No mannered prose. Answer first, short sentences, numbers and names, end on the result.
   When done: SendMessage(to="{agent.notify}", summary="done", message="done + result path").
   """)
   ```
   `notify: lead` in frontmatter means recipient `"main"`.
4. Agents without `after:` start at once
5. Agents with `after:` wait for the SendMessage of those agents. **An after-agent that was not spawned (condition false) is removed from the list.** The agent starts when all live after-agents have sent done.
6. `notify: lead` → the phase is finished
7. **Gate** (Gate protocol)
8. **On Block**: reviewer BLOCK → SendMessage(to="{lang}-developer", summary="fix required", message="review comments") → developer fixes → SendMessage(to="{lang}-reviewer", summary="fixed", message="fixed")
9. **TaskUpdate** task → `completed`

### End
Agents end by themselves. No shutdown or team removal. Reuse an agent in a later phase with `SendMessage(to="{agent}")` and the new task; its context is kept.

---

## Protocol: Gate

### gate: review
1. Read `{phase.artifact}`
2. Show it to the Founder
3. ```
   AskUserQuestion:
     question: "Review of {artifact}."
     options:
       - {label: "Confirm", description: "Continue the pipeline"}
       - {label: "Repeat", description: "Name the changes and rerun the phase"}
       - {label: "Cancel", description: "Stop the pipeline"}
   ```
4. "Repeat" → AskUserQuestion "What to change?" → rerun the phase with the answer
5. "Cancel" → stop the pipeline

### gate: confirm
```
AskUserQuestion:
  question: "Continue the pipeline?"
  options:
    - {label: "Continue", description: "Next phase"}
    - {label: "Stop", description: "Stop the pipeline"}
```

### gate: silent
No stop. Continue.

### Autonomous mode (user_prompts: false)
- review → auto-confirm
- confirm → auto-confirm
- Escalate only on errors
- This does not remove the Step 3 confirmation.

---

## Protocol: On Block (Sequential)

Used when a reviewer returns BLOCK.

1. Read the reviewer's output artifact
2. Find `## Verdict: PASS` or `## Verdict: BLOCK`, plus the findings
3. **PASS** → continue
4. **BLOCK:**
   ```
   retries += 1
   if retries > on_block.max_retries:
     → Autonomous mode: accept with warnings, log in state.json, add an "Unresolved blocks" section to the final report
     → Interactive mode: AskUserQuestion: "Accept with warnings / Stop"
   else:
     Agent(on_block.target) with input: [original_input, reviewer_comments]
     Agent(reviewer) again → goto 1
   ```

Team mode: lead SendMessage(to="{lang}-developer", summary="fix required", message="review comments") → developer fixes → SendMessage(to="{lang}-reviewer", summary="fixed", message="fixed"). Same retry counter.

---

## Protocol: Team Fallback

1. **SendMessage not found** (Step 3.5) → sequential, no question.
2. **Agent(name=...) spawn fails in the first phase** → `state.mode = "sequential"`. AskUserQuestion: "Team mode is not available. Continue in sequential?" Continue with Agent() by the frontmatter `phases[]`.
3. **Spawn fails mid-pipeline** → finish the phase with Agent() without a name. The remaining phases run sequentially.
4. **Do not return to team mode** after a fallback.
5. Finished team phases stay valid. Do not redo them.

---

## Protocol: Resume

### From state.json
1. Read it and find the first phase whose status is not "completed"

### Sequential resume
1. Run Agent() for that phase
2. The agent reads earlier artifacts from disk

### Team resume
1. Spawn the phase's agents again (the old ones have ended)
2. They reread earlier artifacts from disk
3. **Continue in team mode**

Artifacts are the state. Agents are stateless, files persist.

---

## Protocol: Error Handling

1. Check `error_routing` in the pipeline frontmatter
2. If the error has a mapping:

| Action | Behaviour |
|--------|-----------|
| `retry_current` | Rerun the current phase |
| `stop` | AskUserQuestion describing the error |
| `skip` | Skip the phase, continue |
| `{max_retries: N, action: X}` | Retry N times, then the action |

3. No mapping → AskUserQuestion: "Retry / Skip / Stop"

### Canonical error types
`test_fail | review_block | agent_error | timeout`

---

## Protocol: State

### State file: `.claude/output/state/{pipeline}-{task-slug}.json`

```json
{
  "pipeline": "{name}",
  "task": "{task-slug}",
  "mode": "sequential|team",
  "started_at": "{ISO 8601}",
  "phases": {
    "1": {"name": "ANALYSIS", "status": "pending"},
    "2": {"name": "ARCHITECTURE", "status": "in_progress"},
    "3": {"name": "STORAGE", "status": "completed", "completed_at": "..."}
  }
}
```

### Lifecycle
- The router creates it when the pipeline starts (after the TaskList)
- Updated after each phase
- On finish: `status: "done"`
- On error: `status: "failed"` + `error`
- Cleanup: keep the latest per pipeline at the next start

---

## Protocol: Capture

The **router runs it itself**, inline, with no agents. It runs after the last phase and before the final report.

The level is `capture:` in the pipeline frontmatter. Skip on `none`.

**General rules:**
- Before adding an entry, read the file and look for a similar one. Update it instead of duplicating.
- For a new file in `.claude/memory/decisions/`, add a line to `.claude/memory/MEMORY.md` if that index exists.
- Run every step of the level. Skip a step with no data; do not invent.
- Memory files are committed to a public repo: no secrets, personal data or home paths.

### capture: full

For pipelines with an architecture phase (new-code, full-feature).

1. **`.claude/memory/facts.md`**, by section:
   - `## Stack`: REPLACE, **only** if the task changed the stack (new dependency, database or language).
   - `## Key Paths`: MERGE new paths, remove missing ones.
   - `## Active Decisions`: list the current `docs/adr/` files and the current working notes (not the archive).
   - `## Known Issues`: at most 10, remove resolved.
   - `## Last Updated`: task date and slug.
2. **`.claude/memory/decisions/{YYYY-MM-DD}-{task-slug}.md`**: create it **if** a `gate: review` phase (ARCHITECTURE, ANALYSIS) made an architectural choice. Template:
   ```
   # Decision: {title}
   **Date:** {YYYY-MM-DD}
   **Status:** active
   **Pipeline:** {pipeline}/{task-slug}

   ## Context
   ## Decision
   ## Alternatives
   ## Consequences
   ```
   No note for a trivial task (one command, straight implementation). Propose a lasting decision to the Founder as an ADR in `docs/adr/`.
3. **`.claude/memory/patterns.md`**: add to `Naming`, `Architecture` or `Error Handling` **if** the task brought a new recurring pattern (at least 2 uses, or fixed in a decision).

### capture: partial

For pipelines without an architecture phase (fix-code, brainstorm).

1. **`.claude/memory/facts.md`**:
   - `## Key Paths`: MERGE.
   - `## Known Issues`: add the bug and its fix (limit 10, remove resolved).
   - `## Last Updated`: date and slug.
2. **`.claude/memory/issues.md`**: add a row `Date | Issue | Frequency | Resolution`. An existing issue gets a higher `Frequency` and a new `Resolution`. Limit 30 rows (rules in `.claude/skills/memory/SKILL.md`).
3. **`.claude/memory/patterns.md`**: add to `Error Handling` or `Anti-patterns` if an antipattern showed up.

### capture: review

For the review pipeline.

1. **`.claude/memory/facts.md`** → `## Known Issues`: only recurring problems (seen 2 times or more in reviewer output), limit 10.
2. **`.claude/memory/issues.md`**: add recurring issues from the review.
3. **`.claude/memory/patterns.md`**: add antipatterns the reviewer found.

### No memory directory

If `.claude/memory/` is missing, skip capture and put `Capture: skipped (no memory/)` in the final report. Do not create it; that is a bootstrap setting.

---

## Protocol: Finish

1. All phases completed → state.status = "done"
2. **Run the Capture protocol** (if `capture` is not `none`)
3. Final report to the Founder:
   - What was done (summary per phase)
   - Files created and changed
   - What went into memory (paths: facts, decisions, patterns, issues)
   - Unresolved blocks, if any (autonomous mode)
4. Keep the state file for reference (cleaned at the next start)

---

## 5 lead rules (team mode)

1. **Stay quiet**: only the final report, escalations and answers to direct questions
2. **Do not interfere**: do not gather data for agents, pass paths and slugs
3. **Delegate**: agents work alone within a phase; the lead coordinates and does not execute
4. **Strict gates**: a failed phase is not passed over; BLOCK means retry or escalate
5. **Nudge**: a silent agent gets SendMessage(to="{agent}", summary="reminder", message="reminder of the task"). Still silent → escalate
