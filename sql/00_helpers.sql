-- 00_helpers.sql: Stage 0. Shared definitions used by every later script. Safe to re-run.
-- Runs first in run_all.sql, before the diagnosis. It only adds a function; no data is changed.

-- The one definition of a clean order status: 15 raw spellings -> 5 states (F-02).
-- Used by the diagnosis scripts, by the status_clean column (02_fixes.sql) and by the re-checks.
-- To support a new spelling, change it here and nowhere else.
CREATE OR REPLACE FUNCTION clean_status(raw_status text)
RETURNS text
LANGUAGE sql IMMUTABLE
AS $$
    SELECT CASE lower(btrim(raw_status))
               WHEN 'complete' THEN 'completed'
               WHEN 'canceled' THEN 'cancelled'
               ELSE lower(btrim(raw_status))
           END
$$;
