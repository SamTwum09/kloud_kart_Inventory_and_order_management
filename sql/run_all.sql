-- run_all.sql: whole build, top to bottom, against a fresh load.
\set ON_ERROR_STOP on
\echo '##### ENVIRONMENT (for reproducibility)'
SELECT version() AS server_version, current_setting('TimeZone') AS time_zone,
       current_setting('max_connections') AS max_connections, now() AS run_at;
\echo '##### DIAGNOSIS (read-only)'
\ir integrity_checks.sql
\ir contract_checks.sql
\ir costing_queries.sql
\ir gap_queries.sql
\ir waterfall.sql
\echo '##### STAGE 2: fixes'
\ir 02_fixes.sql
\echo '##### STAGE 3: order placement'
\ir 03_place_order.sql
\echo '##### STAGE 4: report before and after'
\ir before_report.sql
\ir after_report.sql
\ir 04_monday_report.sql
\echo '##### STAGE 5: category rollup'
\ir 05_category_rollup.sql
\echo '##### STAGE 7: audit trail'
\ir 07_audit_trail.sql
\echo '##### IMPROVEMENT'
\ir 08_improvement.sql
\ir 08b_improvement_value.sql
\echo '##### PERMISSIONS'
\ir 09_permissions.sql
\echo '##### DONE. Now run race_test.py against this database.'
