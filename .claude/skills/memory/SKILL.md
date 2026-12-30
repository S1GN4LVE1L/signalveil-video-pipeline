---
name: "memory"
description: "How project memory in .claude/memory/ is read and written. Use when recording a working note, a pattern or a recurring problem."
user-invocable: false
---

# Skill: Memory

## Levels

### 1. Facts (`.claude/memory/facts.md`)
Stack, key paths, active decisions, known issues. One short file. Read it first. Update it after a significant change.

### 2. Decisions
Lasting decisions are ADRs in `docs/adr/`. `.claude/memory/decisions/` holds small working notes only. Agents read both.
- File: `.claude/memory/decisions/{YYYY-MM-DD}-{slug}.md`, slug of 3 to 5 words in kebab-case
- At most 20 active. Move older ones to the archive by hand.
- A note that turns out to be a lasting decision is proposed to the Founder as an ADR.

### 3. Archive (`.claude/memory/decisions/archive/`)
Notes older than 30 days or replaced. Read only when searching for context. No hook moves notes there.

### 4. Patterns (`.claude/memory/patterns.md`)
Recurring code patterns: naming, architecture, error handling. Developers and architects write; test developers and reviewers read too.
Rules already in `CLAUDE.md` or `CODING_STANDARDS.md` stay there.

### 5. Issues (`.claude/memory/issues.md`)
Recurring problems from review. Table: Date, Issue, Frequency, Resolution. Reviewers write; analyst and developers read.

## Working note format
```
# Decision: {title}

**Date:** {YYYY-MM-DD}
**Status:** active | superseded | deprecated
**Author:** {agent}

## Context
## Decision
## Alternatives
## Consequences
```

## Writing rules
- Write a note only for an architectural choice, not for each bug.
- Update `facts.md` after a new note or ADR.
- Do not repeat the same fact in facts and notes.
- These files are committed to a public repo: no secrets, personal data or home paths.

## Reading rules
- Always read `facts.md` before work.
- Architects read decisions when planning, reviewers when reviewing.

## issues.md rules
- At most 30 rows.
- Same issue: raise Frequency, do not add a row.
- Over 30: delete resolved rows (Resolution not empty), then the oldest.

## Antipatterns
- A note for every small change.
- Code or config copied into `facts.md`.
- Starting a task without `facts.md`.
- Stale facts left in place.
