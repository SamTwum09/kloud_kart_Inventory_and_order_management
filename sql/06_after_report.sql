-- 06_after_report.sql: Stage 6 (benchmark, optional), AFTER. The one-pass report timed first
-- without, then with, the lookup shortcut orders_customer_date_idx.
-- Runs only when asked for: psql -v benchmarks=1 -f run_all.sql (see run_all.sql).
-- BENCHMARK ONLY: never run against the live database. It drops the shortcut at the start and
-- recreates it in part 2, so the database ends as the build left it and it can be run repeatedly.
-- Needs 02_fixes.sql. Reads data only. Dates are fixed on purpose so results are reproducible.

\timing on
DROP INDEX IF EXISTS orders_customer_date_idx;
VACUUM (ANALYZE) orders;

SELECT customer_id AS busy_customer FROM orders
GROUP BY customer_id ORDER BY count(*) DESC LIMIT 1 \gset
\echo 'busiest customer id:' :busy_customer

\echo '##### PART 1: one-pass report, NO new index #####'

\echo '=== A1. all customers, run 1'
SELECT count(*) AS customers, round(sum(total_spent), 2) AS spent,
       sum(order_count) AS orders, round(sum(spend_12m), 2) AS spent_12m
FROM (
  SELECT o.customer_id, sum(o.total_amount) AS total_spent, count(*) AS order_count,
         sum(o.total_amount) FILTER (WHERE o.order_date >= timestamp '2025-09-01') AS spend_12m
  FROM orders o JOIN customers c ON c.customer_id = o.customer_id
  WHERE o.status_clean IN ('completed','shipped') AND o.order_date < timestamp '2026-09-01'
  GROUP BY o.customer_id) x;

\echo '=== A1. all customers, run 2 (warm)'
SELECT count(*) AS customers, round(sum(total_spent), 2) AS spent,
       sum(order_count) AS orders, round(sum(spend_12m), 2) AS spent_12m
FROM (
  SELECT o.customer_id, sum(o.total_amount) AS total_spent, count(*) AS order_count,
         sum(o.total_amount) FILTER (WHERE o.order_date >= timestamp '2025-09-01') AS spend_12m
  FROM orders o JOIN customers c ON c.customer_id = o.customer_id
  WHERE o.status_clean IN ('completed','shipped') AND o.order_date < timestamp '2026-09-01'
  GROUP BY o.customer_id) x;

\echo '=== A2. correctness: same 200 customers as the old report (expect 1698589.46 / 589 / 1660383.97)'
SELECT count(*) AS customers_with_orders, round(sum(total_spent), 2) AS spent,
       sum(order_count) AS orders, round(sum(spend_12m), 2) AS spent_12m
FROM (
  SELECT o.customer_id, sum(o.total_amount) AS total_spent, count(*) AS order_count,
         sum(o.total_amount) FILTER (WHERE o.order_date >= timestamp '2025-09-01') AS spend_12m
  FROM orders o JOIN customers c ON c.customer_id = o.customer_id
  WHERE o.status_clean IN ('completed','shipped') AND o.order_date < timestamp '2026-09-01'
    AND o.customer_id BETWEEN 100001 AND 100200
  GROUP BY o.customer_id) x;

\echo '=== A3. plan of the one-pass report'
EXPLAIN (ANALYZE, BUFFERS)
SELECT o.customer_id, sum(o.total_amount), count(*),
       sum(o.total_amount) FILTER (WHERE o.order_date >= timestamp '2025-09-01')
FROM orders o JOIN customers c ON c.customer_id = o.customer_id
WHERE o.status_clean IN ('completed','shipped') AND o.order_date < timestamp '2026-09-01'
GROUP BY o.customer_id;

\echo '=== A4. look up ONE customer, no index'
EXPLAIN (ANALYZE, BUFFERS)
SELECT sum(total_amount), count(*) FROM orders
WHERE customer_id = :busy_customer AND status_clean IN ('completed','shipped')
  AND order_date < timestamp '2026-09-01';

\echo '##### PART 2: add ONE index, then measure again #####'
CREATE INDEX orders_customer_date_idx ON orders (customer_id, order_date) INCLUDE (total_amount, status_clean);
VACUUM (ANALYZE) orders;
SELECT pg_size_pretty(pg_relation_size('orders_customer_date_idx')) AS index_size,
       pg_size_pretty(pg_relation_size('orders')) AS table_size;

\echo '=== B1. all customers WITH index, run 1'
SELECT count(*) AS customers, round(sum(total_spent), 2) AS spent,
       sum(order_count) AS orders, round(sum(spend_12m), 2) AS spent_12m
FROM (
  SELECT o.customer_id, sum(o.total_amount) AS total_spent, count(*) AS order_count,
         sum(o.total_amount) FILTER (WHERE o.order_date >= timestamp '2025-09-01') AS spend_12m
  FROM orders o JOIN customers c ON c.customer_id = o.customer_id
  WHERE o.status_clean IN ('completed','shipped') AND o.order_date < timestamp '2026-09-01'
  GROUP BY o.customer_id) x;

\echo '=== B1. all customers WITH index, run 2 (warm)'
SELECT count(*) AS customers, round(sum(total_spent), 2) AS spent,
       sum(order_count) AS orders, round(sum(spend_12m), 2) AS spent_12m
FROM (
  SELECT o.customer_id, sum(o.total_amount) AS total_spent, count(*) AS order_count,
         sum(o.total_amount) FILTER (WHERE o.order_date >= timestamp '2025-09-01') AS spend_12m
  FROM orders o JOIN customers c ON c.customer_id = o.customer_id
  WHERE o.status_clean IN ('completed','shipped') AND o.order_date < timestamp '2026-09-01'
  GROUP BY o.customer_id) x;

\echo '=== B2. plan of the one-pass report WITH index'
EXPLAIN (ANALYZE, BUFFERS)
SELECT o.customer_id, sum(o.total_amount), count(*),
       sum(o.total_amount) FILTER (WHERE o.order_date >= timestamp '2025-09-01')
FROM orders o JOIN customers c ON c.customer_id = o.customer_id
WHERE o.status_clean IN ('completed','shipped') AND o.order_date < timestamp '2026-09-01'
GROUP BY o.customer_id;

\echo '=== B3. look up ONE customer WITH index'
EXPLAIN (ANALYZE, BUFFERS)
SELECT sum(total_amount), count(*) FROM orders
WHERE customer_id = :busy_customer AND status_clean IN ('completed','shipped')
  AND order_date < timestamp '2026-09-01';
