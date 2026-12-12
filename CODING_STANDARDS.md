# Coding standards

Rules the reviewer enforces. Mechanical rules belong in `tests/invariants_test.sh`, not here.

- **Glossary terms only.** Founder-facing text (Attention, notifications, frontmatter, daily note lines, `score_breakdown` sources) and schema values use `GLOSSARY.md` terms and never a word it lists under _Avoid_. A missing term is raised for `/domain-modeling`, not invented in code.
- **The DB owns state (ADR 0002).** Markdown is a view: code reads state from SQLite and rewrites files from it, never the reverse, except a Founder folder move read by reconcile and, with a move to `approved/` at Gate 2, the Packaging keys `title`, `thumbnail` and `publish_at`.
- **Every guard is mutation-checked.** A new guard comes with a test that fails when the guard is broken, and a line in `tests/mutations.sh` that proves it.
- **Tests at the command boundary.** Run the real `bin/` entry point against fixture Vault, DB and a fake `claude`; no unit tests of internals.
