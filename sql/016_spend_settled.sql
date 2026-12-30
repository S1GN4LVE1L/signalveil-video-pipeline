-- A Higgsfield call is settled once its outcome is known: made, failed or never submitted. Until then its Shot waits for the
-- Founder and is never submitted again. day: the api_calls day its credits are booked on, to free them there.
BEGIN;
ALTER TABLE spend ADD COLUMN settled INTEGER NOT NULL DEFAULT 0 CHECK (settled IN (0, 1));
ALTER TABLE spend ADD COLUMN day TEXT;
UPDATE spend SET settled = 1 WHERE job_id IS NOT NULL;
COMMIT;
