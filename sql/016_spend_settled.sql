-- A Higgsfield call is settled once its outcome is known: made, failed or never submitted. Until then its Shot waits for the
-- Founder and is never submitted again. day: the api_calls day its credits are booked on, to free them there.
-- An old call is settled only where its Shot has that step's result or a local card: its job id was stored before the result was.
-- The version is set here too: ALTER TABLE can't run twice, so a stop between the two must not be possible.
BEGIN;
ALTER TABLE spend ADD COLUMN settled INTEGER NOT NULL DEFAULT 0 CHECK (settled IN (0, 1));
ALTER TABLE spend ADD COLUMN day TEXT;
UPDATE spend SET settled = 1 WHERE EXISTS (SELECT 1 FROM shots s WHERE s.slug = spend.slug AND s.n = spend.shot
  AND (s.fallback IS NOT NULL OR CASE spend.step WHEN 'still' THEN s.still_file ELSE s.clip_file END IS NOT NULL));
PRAGMA user_version = 16;
COMMIT;
