# Plan: #11 Gate 2 and Distribution: private scheduled YouTube upload

Issue: GitHub #11. Plan Phase 7 (v1 cut: a simple title and thumbnail, no vidIQ shortlist or A/B), ADR 0004.

## Decisions
- **`sql/013_distribution.sql`**: `packaging(slug, title, thumbnail, publish_at)` and `uploads(slug PRIMARY KEY, session_uri, video_id, created_at)`. `gate2_approved` and `scheduled` are already in the state CHECK (010), so `videos` is not rebuilt.
- **`bin/gate2.py`** (Packaging draft) runs on each `gate2_pending` Short without a `packaging` row:
  - `title`: the tool-less `sv-claude title` (`prompts/title.md`, `schemas/title.schema.json`) over the approved Script only (hook, Outline, narration), retried once. If both replies are unusable, the Opportunity's working title.
  - `thumbnail`: `thumbnail.jpg` in `$SV_MEDIA_DIR/<slug>/`, made by ffmpeg from the Still of the Script's thumbnail plate Shot, or from a frame of `final.mp4` without one (one path, and a JPEG stays under thumbnails.set's 2 MB).
  - `publish_at`: the first Mon, Wed or Fri after `SV_TODAY`, 17:00 local time, written `YYYY-MM-DD HH:MM`.
  - The three go into the `packaging` row, the Video file's frontmatter, and a `## Gate 2` section that says they can be edited. The draft passes the same check reconcile makes (one function, in reconcile.py).
- **Reconcile at Gate 2** (ADR 0002: a Founder edit read as input, only these three keys, only on the move to approved/):
  - A `gate2_pending` Video moved to approved/ has its `title`, `thumbnail` and `publish_at` read and checked:
    - `title`: 1–100 characters, no `<` or `>`, no control characters (YouTube's title rules).
    - `thumbnail`: one of the Video's own JPEG or PNG files in `$SV_MEDIA_DIR/<slug>/`, at most 2 MB (thumbnails.set); empty means YouTube picks a frame.
    - `publish_at`: `YYYY-MM-DD HH:MM`, later than now.
  - Valid: they replace the `packaging` row; state `gate2_approved`.
  - Invalid, or no `packaging` row yet: Held with the reason, nothing fixed. Moved to approved/ again, the keys are checked again (a Held Video with a `packaging` row is Held at Gate 2; one without goes back to Gate 2 and gets its draft); rejected/ rejects it.
  - An approval at Gate 2 drops an `uploads` row that has no `video_id` (see below).
- **`bin/distribute.py`** (the Distribution worker; no model, no MCP): for each `gate2_approved` Short.
  - It alone reads `$SV_CONFIG_DIR/youtube-upload` (JSON `client_id`, `client_secret`, `refresh_token`). The file must be mode 600 or it refuses and makes no request.
  - Refreshes the access token (`SV_OAUTH_BASE`, default `https://oauth2.googleapis.com`).
  - Resumable `videos.insert` (`SV_YOUTUBE_BASE`, default `https://www.googleapis.com`), `part=snippet,status`:
    - snippet: title, description;
    - status: `privacyStatus: private`, `publishAt` (RFC 3339 with the local offset), `selfDeclaredMadeForKids: false`, `containsSyntheticMedia: true`.
  - Description: `Sources:` and each Claim's source link (each link once, in Claim order), then "The voice and some visuals in this video are AI-made."
  - The video id is stored first; then `thumbnails.set`, then `scheduled` (folder published/). A thumbnail that fails is an `UPLOAD-<slug>` Attention item and only the thumbnail is tried again next run, never a second insert.
- **Idempotency**: the session URI is stored in `uploads` (slug PRIMARY KEY, a plain INSERT) before any byte is sent.
  - A re-run with a `video_id` skips the upload.
  - A re-run with only a session asks for its status (`Content-Range: bytes */size`): finished gives the id; 308 resumes after the `Range` it reports (inclusive; none means from 0); a 5xx or network error is tried again next run.
  - Anything else (404/410, a failed finish) Holds the Video: a finished upload whose id was never stored looks the same as an expired session, so distribute.py never starts a second session by itself. Only the Founder's approval at Gate 2 drops the row.
  - A second run that loses the INSERT race abandons its session.
  - The session URI must have the YouTube base's scheme, host and port (parsed, not a prefix), checked before the token is sent to it.
- **Publish time passed** (checked before any bytes are sent, new session or resumed): Held. The Founder sets a new `publish_at` and moves it to approved/.
- **Failures**: one open `UPLOAD-<slug>` Attention item, kept current, retried next run. Reconcile leaves `UPLOAD-` items alone; they are resolved once the Video is scheduled.
- **`bin/youtube-auth.py`** (once, by the Founder):
  - reads Google's OAuth client file `$SV_CONFIG_DIR/youtube-client.json` (mode 600);
  - loopback redirect on 127.0.0.1, PKCE and `state`, scope `https://www.googleapis.com/auth/youtube.upload` only; it prints the URL to open (no browser launched);
  - writes `youtube-upload` with mode 600.
- **Invariants**: `youtube-upload` is named only in `bin/distribute.py` and `bin/youtube-auth.py`; `distribute.py` calls no model or MCP server.

## Tests
`tests/distribute_test.sh`: a fake OAuth and YouTube endpoint (python http.server started inside the test), a fake claude, a fixture `gate2_pending` Short.
- gate2.py drafts the title (schema-checked), the thumbnail plate Still and the next Mon/Wed/Fri 17:00 into the file.
- The Founder's edited title is used.
- An invalid edit (title with `<`, thumbnail outside the Video's folder, past publish_at) is Held with the reason; fixed and moved again → `gate2_approved`.
- One insert request: private, publishAt, not made for kids, synthetic media, the description's sources and AI line, thumbnails.set on the returned id; state `scheduled`.
- A re-run makes no second insert.
- An interrupted upload resumes from the reported Range, with no second insert, and the bytes received equal the file.
- An expired session Holds; re-approval starts one new session.
- A session URI on another host is refused before the token is sent.
- A publish time that passes before sending is Held.
- A token file that isn't mode 600 is refused, with no request.
- youtube-auth.py against the fake OAuth: the scope is youtube.upload only, and the token file is written mode 600.

## Unverified
No real Google call. The OAuth client, consent screen and the first real upload are the Founder's to do once (see the PR).
