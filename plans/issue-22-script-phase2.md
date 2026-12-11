# Plan: #22 Script Phase 2 fields and #6 review follow-ups

Issue: GitHub #22. Plan Phase 2 ("Script body: hook, outline beats, narration, on-screen source tags per claim"; frontmatter `people`, `terms`, `opp_id`, `pillar`, `format_hint`), spec story 37 (captions use `terms` as vocabulary).

## Decisions
- **Writer reply** (`schemas/script.schema.json`, strict: every field required): `hook`, `outline` (2–6 spoken-order points; not "beats", Beat is a glossary term), `narration`, `people` (real people, companies and brands named), `terms` (proper nouns and jargon a speech recogniser could mishear), `claims[{claim, source_url}]`. Each `people` and `terms` entry must appear word for word in the hook or narration (#9 compares them with the transcript), else the reply is unusable.
- **Stored Scripts written before #22 stay valid**: the schema checks only writer replies; code reading `scripts.script` uses `.get` for the new fields.
- **`pillar`, `format_hint`**: already validated on the Opportunity. They go to the writer as input and into the Script file frontmatter from the Opportunity; the model does not write them again.
- **On-screen source tag**: derived in code from the cited URL's host (minus `www.`), stored on each Script Claim as `source_tag`, like its `text`. Never model-written (spec story 28: exact content can't be hallucinated).
- **Hold moves to `videos.hold`** (`sql/009_hold.sql`, backfilled from `scripts.hold`, old column dropped). Reconcile then knows only "a `flagged` Video has a hold, shown in Attention; approved/ sends it back to `approved` and clears it" and never reads `scripts`.
- Not in this PR: retiring `bin/video-scripts.sh` in rss-signalveil (separate PR by the lead).

## Smells (issue list)
- One per-Video loop in `main()` (`advance(db, state, step, ...)`); the writer's `INSERT OR REPLACE` still wipes old verdicts.
- One prompt-assembly path: `ask(worker, schema, errors, **tagged)` builds the prompt from `prompts/<worker>.md`, the schema and the tagged untrusted JSON.
- Steps return the bare reason; `HELD` is added once where the hold is stored.
- `canonical`, `clean`, `check_keywords`, `schema_errors` (with `KEYWORDS`, `TYPES`), `domain`, `PRIMARY_HOSTS` move to `lib/svdb.py`; `scripts.py` no longer imports `bin/opportunities.py`.
- Unused `note` removed from `schemas/verdicts.schema.json`; verdict words in one `VERDICT_WORDS` map used by hold and file; `data()` renamed `untrusted_json()`; shorter index chains; clearer test names.

## Tests (tests/scripts_test.sh)
- Writer reply missing any new field, or naming a person or term not spoken: held after one retry.
- Script file shows the frontmatter `pillar`, `format_hint`, `people`, `terms`, the Outline and each Claim's source tag; model text in outline/people/terms can't plant a line.
- A Script stored before #22 (no new fields) at `scripted` is judged and its file renders.
- A version-8 DB with a Held Script keeps the hold in Attention after the migration.
- Injection: the stored verdict, state and hold for the hostile source page equal those for the same page with the injection removed (fake judge keyed on Claim text, reading only inside its tags, obeying instructions found outside `<sources>`; one Claim the page doesn't state).
- `tests/mutations.sh`: one line per new guard; moved guards re-pointed to `lib/svdb.py`.
