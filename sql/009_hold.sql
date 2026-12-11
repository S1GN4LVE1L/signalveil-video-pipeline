-- #22 why a Video is Held (state flagged) lives on the Video, so reconcile need not know which step held it; NULL when not Held.
ALTER TABLE videos ADD COLUMN hold TEXT;
UPDATE videos SET hold = (SELECT hold FROM scripts WHERE scripts.slug = videos.slug) WHERE state = 'flagged';
ALTER TABLE scripts DROP COLUMN hold;
