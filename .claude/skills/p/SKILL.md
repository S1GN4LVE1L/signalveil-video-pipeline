---
name: "p"
description: "Short alias for /pipeline. Use when the Founder types /p with or without a task."
user-invocable: true
argument-hint: "[task description]"
---

> **CRITICAL: keep the directory `skills/p/`.**

# Skill: Pipeline Alias

Call `/pipeline` with the arguments as given. The router still asks for confirmation before it starts a pipeline.

Examples:
- `/p review` = `/pipeline review`
- `/p fix the failing voice step` = `/pipeline fix the failing voice step`
- `/p` = `/pipeline` (no arguments)
