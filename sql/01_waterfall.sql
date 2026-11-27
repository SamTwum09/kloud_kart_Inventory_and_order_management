-- 01_waterfall.sql: Stage 1 (diagnosis). Order reconciliation: how the 159,384 loaded orders become
-- the 124,025 the Monday report counts, with the value at each step.
-- Rule: completed and shipped count (ADR-003), using clean_status() from 00_helpers.sql.
-- Read-only. Safe to re-run.

-- The cut-off is the day after the last real data (2026-08-31, ADR-006). It is fixed here on
-- purpose, so the diagnosis gives the same answer every time it is run. The live report does not
-- use this value: it reads report_settings.as_of_date (04_monday_report.sql).
\set cutoff_date '2026-09-01'

\echo '=== W. order waterfall for the Monday report'
WITH o AS (
    SELECT o.order_id, o.total_amount,
           clean_status(o.status) AS st,
           EXISTS (SELECT 1 FROM customers c WHERE c.customer_id = o.customer_id) AS cust_ok,
           (o.order_date < timestamp :'cutoff_date') AS date_ok
    FROM orders o),
stages AS (
    SELECT 1 AS n, '1. all orders loaded' AS stage, count(*) AS orders, round(sum(total_amount)) AS value FROM o
    UNION ALL
    SELECT 2, '2. minus cancelled / refunded / pending', count(*), round(sum(total_amount))
      FROM o WHERE st IN ('completed', 'shipped')
    UNION ALL
    SELECT 3, '3. minus customer does not exist', count(*), round(sum(total_amount))
      FROM o WHERE st IN ('completed', 'shipped') AND cust_ok
    UNION ALL
    SELECT 4, '4. minus dated after 2026-08-31', count(*), round(sum(total_amount))
      FROM o WHERE st IN ('completed', 'shipped') AND cust_ok AND date_ok)
SELECT n, stage, orders,
       orders - lag(orders) OVER (ORDER BY n) AS delta_orders,
       value,
       value - lag(value) OVER (ORDER BY n) AS delta_value
FROM stages ORDER BY n;

\echo '=== W2. of the orders that survive, how many have a lines-vs-total disagreement'
SELECT count(*) AS surviving_orders,
       count(*) FILTER (WHERE abs(o.total_amount - l.lt) > 0.01) AS total_disagrees_with_lines,
       round(sum(abs(o.total_amount - l.lt)) FILTER (WHERE abs(o.total_amount - l.lt) > 0.01)) AS gross_diff
FROM orders o
JOIN (SELECT order_id, sum(quantity * unit_price) AS lt FROM order_items GROUP BY order_id) l
  ON l.order_id = o.order_id
WHERE clean_status(o.status) IN ('completed', 'shipped')
  AND o.customer_id IN (SELECT customer_id FROM customers)
  AND o.order_date < timestamp :'cutoff_date';

\echo '=== W3. customers who would appear on the report'
SELECT count(DISTINCT o.customer_id) AS customers_with_counted_orders,
       count(DISTINCT lower(btrim(c.email))) AS distinct_emails
FROM orders o JOIN customers c ON c.customer_id = o.customer_id
WHERE clean_status(o.status) IN ('completed', 'shipped')
  AND o.order_date < timestamp :'cutoff_date';
