# Plan: #12 Schedule and housekeeping

Issue: GitHub #12. Plan: grill decisions (Failures, Timing, Retention, nightly backup) in `plans/video-pipeline.md`.

## Decisions
- **`bin/stage.sh <command in bin/>`** runs one step: on a non-zero exit it tries once more; failing again, it opens one `STAGE-<name>` Attention item (kept current, resolved on the next success) and runs `$SV_NOTIFY` (default `notify-send`) when the item is new, as reconcile does. It exits non-zero then, so the service shows failed.
- **`sql/013_stage_runs.sql`**: `stage_runs(id, stage, try, started_at, ended_at, exit_code)`, one row per try (#13 reads the timings). 013 is the next number on main; #11 adds `013_distribution.sql`, so one of them is renumbered at merge.
- **`bin/advance.sh`**: reconcile → scripts → voice → shots → check → assemble → gate2 → distribute, each through `stage.sh`; one failing does not stop the later ones; a step not in `bin/` yet (gate2.py, distribute.py before #11) is skipped with a log line. `flock -n` on `$SV_STATE_DIR/advance.lock`: a run while one is going does nothing.
- **reconcile** leaves `STAGE-*` items to stage.sh (else it resolves them and the next failure notifies again).
- **`bin/nightly.py`** (through `stage.sh`):
  - Backup: SQLite's backup API to `$SV_MEDIA_DIR/backups/opportunities-<SV_TODAY>.db` (temp name, then renamed); after it, only the 14 newest `opportunities-YYYY-MM-DD.db` are kept. Slugs end in `-<6 hex>`, so `backups` is never a Video's folder.
  - Retention, only for Videos in state `scheduled` (past Gate 2 and on YouTube; a `gate2_approved` or Held Video still needs its render and thumbnail):
    - work files (everything in `$SV_MEDIA_DIR/<slug>/` but `final.mp4`): when its local date `date(videos.updated_at, localtime) + 7 days < SV_TODAY`. `updated_at` is set when the Video is scheduled, which is at or after the Gate 2 pass, so nothing goes early.
    - `final.mp4`: when `date(packaging.publish_at) + 90 days < SV_TODAY` (#11's `packaging` table).
- **`systemd/`** user units, rendered with the repo path by **`bin/install-timers.sh`** into `${XDG_CONFIG_HOME:-~/.config}/systemd/user`, then `systemctl --user daemon-reload`, `enable --now` of the three timers, and `list-timers`. `--list` prints the units and schedules and installs nothing.
  - `sv-opportunities.timer` 06:45 daily (Persistent) → `stage.sh feed-opportunities.sh`
  - `sv-advance.timer` `07..22:00/15` and `23:00` → `advance.sh`
  - `sv-nightly.timer` 03:30 (Persistent) → `stage.sh nightly.py`
  - Services read `~/.config/signalveil-pipeline.env` (optional) for `VAULT`, `SV_*` and `PATH`; not in `~/.config/signalveil/`, whose files must all be mode-600 credentials.

## Tests (`tests/schedule_test.sh`, one block per acceptance criterion)
- Timers installed and listed: `--list` names the three timers and their schedules; install into a temp `XDG_CONFIG_HOME` with a fake `systemctl` on PATH: units written with the repo path, the three timers enabled, list-timers run; `systemd-analyze --user verify` on them (skipped with a message when systemd-analyze is missing).
- Forced failure: a fake step failing twice runs twice (2 `stage_runs` rows), opens one Attention item, notifies once; failing again notifies no more; a success resolves it. reconcile leaves the item open. advance: a failing middle step doesn't stop later ones; a missing step is skipped; with the lock held nothing runs.
- Backup: 16 nights give 14 files, the newest; a stray file in `backups/` stays; a backup holds the DB's rows.
- Retention: expired work files and MP4 go; exactly 7 / 90 days, a future publish time, a `gate2_approved` Video and a Video without a folder are untouched.

## Unverified
The services' environment on the Founder's machine (PATH for node/ffmpeg, `SV_*`), and `notify-send` from a user service.
