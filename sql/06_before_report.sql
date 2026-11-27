-- 06_before_report.sql: Stage 6 (benchmark, optional), BEFORE. The slow shape of the report: one
-- subquery per figure per customer, timed on 200 and 400 customers, plus the plan for 20
-- customers. The whole run is extrapolated from these samples (see measurement_report.md).
-- Runs only when asked for: psql -v benchmarks=1 -f run_all.sql (see run_all.sql).
-- BENCHMARK ONLY: never run against the live database.
-- Needs 02_fixes.sql (uses status_clean). Changes nothing except refreshing statistics.
-- Takes about 30 seconds. Dates are fixed on purpose so results are reproducible.

\timing on
SET statement_timeout = '300s';
ANALYZE orders;

\echo '=== B1. naive correlated report, 200 customers'
SELECT count(*) AS customers, sum(total_spent) AS spent, sum(order_count) AS orders, sum(spend_12m) AS spent_12m
FROM (
  SELECT c.customer_id,
    (SELECT sum(o.total_amount) FROM orders o
      WHERE o.customer_id = c.customer_id AND o.status_clean IN ('completed','shipped')
        AND o.order_date < timestamp '2026-09-01') AS total_spent,
    (SELECT count(*) FROM orders o
      WHERE o.customer_id = c.customer_id AND o.status_clean IN ('completed','shipped')
        AND o.order_date < timestamp '2026-09-01') AS order_count,
    (SELECT sum(o.total_amount) FROM orders o
      WHERE o.customer_id = c.customer_id AND o.status_clean IN ('completed','shipped')
        AND o.order_date >= timestamp '2025-09-01' AND o.order_date < timestamp '2026-09-01') AS spend_12m
  FROM customers c
  WHERE c.customer_id BETWEEN 100001 AND 100200
) x;

\echo '=== B2. same, 400 customers (does time double?)'
SELECT count(*) AS customers, sum(total_spent) AS spent, sum(order_count) AS orders, sum(spend_12m) AS spent_12m
FROM (
  SELECT c.customer_id,
    (SELECT sum(o.total_amount) FROM orders o
      WHERE o.customer_id = c.customer_id AND o.status_clean IN ('completed','shipped')
        AND o.order_date < timestamp '2026-09-01') AS total_spent,
    (SELECT count(*) FROM orders o
      WHERE o.customer_id = c.customer_id AND o.status_clean IN ('completed','shipped')
        AND o.order_date < timestamp '2026-09-01') AS order_count,
    (SELECT sum(o.total_amount) FROM orders o
      WHERE o.customer_id = c.customer_id AND o.status_clean IN ('completed','shipped')
        AND o.order_date >= timestamp '2025-09-01' AND o.order_date < timestamp '2026-09-01') AS spend_12m
  FROM customers c
  WHERE c.customer_id BETWEEN 100001 AND 100400
) x;

\echo '=== B3. the plan for 20 customers (read it inside out: look for Seq Scan and loops=)'
EXPLAIN (ANALYZE, BUFFERS)
SELECT c.customer_id,
  (SELECT sum(o.total_amount) FROM orders o
    WHERE o.customer_id = c.customer_id AND o.status_clean IN ('completed','shipped')
      AND o.order_date < timestamp '2026-09-01') AS total_spent
FROM customers c
WHERE c.customer_id BETWEEN 100001 AND 100020;

RESET statement_timeout;   -- do not carry the 300 s limit into the rest of run_all.sql
