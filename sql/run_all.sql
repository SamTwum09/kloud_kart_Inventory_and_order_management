-- run_all.sql: the whole build, top to bottom, against a fresh load.
--
-- File names follow one scheme: NN_name.sql, where NN is the stage. Files that share a stage
-- share its number (the five 01_ diagnosis scripts, the two 06_ benchmarks, and so on).
-- schema.sql, load.sql and race_test.py keep the names they were supplied with.
--
-- Stage order: 00 shared definitions, 01 diagnosis, 02 fixes, 03 order placement, 04 Monday
-- report, 05 category rollup, 06 before/after benchmarks (optional, see below), 07 audit trail,
-- 08 improvement, 09 permissions. The two 10_ scripts are not part of the build: they re-check
-- the figures quoted in the write-ups and are run on their own, after the build.
--
-- Stage 6 is skipped by default: the slow "before" report takes about 30 seconds and is only
-- needed to reproduce the timings in measurement_report.md. To include it:
--     psql -v benchmarks=1 -f run_all.sql
\set ON_ERROR_STOP on
\echo '##### ENVIRONMENT (for reproducibility)'
SELECT version() AS server_version, current_setting('TimeZone') AS time_zone,
       current_setting('max_connections') AS max_connections, now() AS run_at;
\echo '##### STAGE 0: shared definitions'
\ir 00_helpers.sql
\echo '##### STAGE 1: diagnosis (read-only)'
\ir 01_integrity_checks.sql
\ir 01_contract_checks.sql
\ir 01_costing_queries.sql
\ir 01_gap_queries.sql
\ir 01_waterfall.sql
\echo '##### STAGE 2: fixes'
\ir 02_fixes.sql
\echo '##### STAGE 3: order placement'
\ir 03_place_order.sql
\echo '##### STAGE 4: the Monday report'
\ir 04_monday_report.sql
\echo '##### STAGE 5: category rollup'
\ir 05_category_rollup.sql
\if :{?benchmarks}
\echo '##### STAGE 6: report benchmarks, before and after (requested with -v benchmarks=1)'
\ir 06_before_report.sql
\ir 06_after_report.sql
\else
\echo '##### STAGE 6: report benchmarks skipped (add -v benchmarks=1 to run them, about 30 s extra)'
\endif
\echo '##### STAGE 7: audit trail'
\ir 07_audit_trail.sql
\echo '##### STAGE 8: improvement'
\ir 08_improvement.sql
\ir 08_improvement_value.sql
\echo '##### STAGE 9: permissions'
\ir 09_permissions.sql
\echo '##### DONE. Now run race_test.py against this database.'
