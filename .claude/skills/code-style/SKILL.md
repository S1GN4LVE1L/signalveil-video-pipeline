---
name: "code-style"
description: "Naming, file structure and antipatterns for Python, bash and TypeScript here. Use when writing or reviewing code in bin/, lib/, sql/, tests/ or video/."
user-invocable: false
---

# Skill: Code Style

`CODING_STANDARDS.md`, `CLAUDE.md` and `GLOSSARY.md` win over this file.

## Python and bash (`bin/`, `lib/`, `sql/`, `tests/*.sh`)

| Element | Convention | Example |
|---------|------------|---------|
| Python function / constant | `snake_case` / `UPPER_CASE` | `public_ip`, `PRIMARY_HOSTS` |
| Command | `bin/<verb or noun>.py`; shell in kebab-case | `bin/voice.py`, `bin/wait-ci.sh` |
| Sourced shell function | `sv_` prefix | `sv_secrets_check` |
| Env var | `VAULT`, `CLAUDE`, else `SV_*` | `SV_STATE_DIR` |
| Migration | `sql/NNN_name.sql` | `sql/013_distribution.sql` |
| Attention slug | `<PREFIX>-<slug>` | `VOICE-<slug>` |

File structure:
1. Docstring: what the command does, what state it leaves, its Env.
2. One `import a, b, c` line, stdlib only. Then `sys.path.insert(0, .../lib)`, then `from svdb import ...` by name.
3. `sys.dont_write_bytecode = True` before importing another command.
4. `log()` prints `<command>: msg` to stderr. `main()` sits behind `if __name__ == "__main__":`.
5. Shell starts with `set -euo pipefail`. `bin/stage.sh` and `bin/advance.sh` leave out `-e` to handle failures.

Comments give the reason. A known limit is marked `# shortcut:` with when to widen it.

Errors:
- One bad Video: catch per row, `log(repr(e))`, an Attention entry, next row. State stays, exit 0.
- A failed run: `sys.exit("<command>: why")`.
- Helpers return `None` on failure, and callers fail closed.

```python
# right: state checked, so a Founder move wins
db.execute("UPDATE videos SET state = 'checked' WHERE slug = ? AND state = 'producing'", (slug,))
# wrong: overwrites a Founder move, SQL built from a string
db.execute(f"UPDATE videos SET state = 'checked' WHERE slug = '{slug}'")
```

Avoid: a model started outside `bin/sv-claude` (even the bare word "claude" in another code file fails `tests/invariants_test.sh`), a paid call before its credits are reserved, a fetch without the SSRF guard, an edited migration, a new Attention prefix without its `NOT GLOB` line in `bin/reconcile.py`.

## TypeScript (`video/`)

TypeScript 5.9 with `strict` and `noUnusedLocals`. Prettier: 2 spaces, double quotes, semicolons.

| Element | Convention | Example |
|---------|------------|---------|
| Component, composition id, fixture | One shared PascalCase name | `StatCard` |
| Hook, helper | camelCase | `useIn` |
| Prop sent by Python | snake_case, as sent | `source_tag`, `duration_s` |

- Shot components live in `video/src/Shots.tsx`, the Short in `video/src/Short.tsx`, compositions in `video/src/Root.tsx`.
- Imports: `react`, `remotion`, `./theme`, sibling components, fixtures. Relative paths.
- Named exports only. Prop types inline: `React.FC<{ title: string }>`.
- Inline style objects. Card Shots are wrapped in `Frame`.
- `video/theme.json` is the source of colours, fonts, size, fps and bumper. Components import `theme` from `./theme`. Colours stay `#RRGGBB`.
- Everything on screen is a function of `useCurrentFrame()`. Seconds become frames with `fps`.

```tsx
// right
<div style={{ color: theme.muted, opacity: useIn() }}>Source {source_tag}</div>
// wrong: fixed colour, timer state, camelCase prop Python never sends
<div style={{ color: "#8B98A5", opacity: on ? 1 : 0 }}>Source {sourceTag}</div>
```

Avoid: timers, state, `Date.now()`, `Math.random()`, network requests in a render, `any`, `@ts-ignore`, CSS files, a new dependency without a reason. A prop changes in `timeline()` in `bin/assemble.py`, the component and the fixture together.

Lint: `npm --prefix video run lint`. CI does not run it. It needs `npm ci` in `video/` and the sandbox off.
