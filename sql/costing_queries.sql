-- costing_queries.sql: Stage 1 (diagnosis). Puts a size and a money value on each fault that
-- integrity_checks.sql finds:
-- status spellings, customers that do not exist, duplicate customers, stock gaps, totals against
-- lines, late dates, the odd categories.
-- Read-only. Safe to re-run. Dates are fixed on purpose (real data ends 2026-08-31; 'today' was
-- 2026-11-24) so the results stay reproducible.

\echo '=== A. order status: cleaned spellings, count and value'
SELECT CASE lower(btrim(status)) WHEN 'complete' THEN 'completed'
                                 WHEN 'canceled' THEN 'cancelled'
                                 ELSE lower(btrim(status)) END AS status_clean,
       count(*) AS orders, round(sum(total_amount)) AS value
FROM orders GROUP BY 1 ORDER BY 1;

\echo '=== B. what a naive filter (status = completed) misses'
SELECT 'naive: status = completed' AS filter, count(*) AS orders, round(sum(total_amount)) AS value
FROM orders WHERE status = 'completed'
UNION ALL
SELECT 'cleaned: complete or completed', count(*), round(sum(total_amount))
FROM orders WHERE lower(btrim(status)) IN ('complete', 'completed');

\echo '=== C. orders whose customer does not exist'
SELECT 'orphan-customer orders' AS what, count(*) AS orders,
       count(DISTINCT customer_id) AS distinct_ids, round(sum(total_amount)) AS value
FROM orders o
WHERE NOT EXISTS (SELECT 1 FROM customers c WHERE c.customer_id = o.customer_id)
UNION ALL
SELECT 'all orders', count(*), count(DISTINCT customer_id), round(sum(total_amount))
FROM orders;

\echo '=== D1. duplicate customers: how much is split across two rows'
WITH k AS (
    SELECT customer_id, lower(btrim(email)) AS em,
           count(*) OVER (PARTITION BY lower(btrim(email))) AS grp
    FROM customers)
SELECT count(*) AS customer_rows,
       count(DISTINCT em) AS distinct_people_by_email,
       count(*) FILTER (WHERE grp > 1) AS rows_in_dup_groups,
       (SELECT count(*) FROM orders o JOIN k k2 ON k2.customer_id = o.customer_id
        WHERE k2.grp > 1) AS orders_on_dup_rows,
       (SELECT round(sum(o.total_amount)) FROM orders o JOIN k k2 ON k2.customer_id = o.customer_id
        WHERE k2.grp > 1) AS value_on_dup_rows
FROM k;

\echo '=== D2. top-100 spenders: how many differ if duplicates are merged (cancelled excluded)'
WITH base AS (
    SELECT c.customer_id, lower(btrim(c.email)) AS em, o.total_amount
    FROM orders o JOIN customers c ON c.customer_id = o.customer_id
    WHERE lower(btrim(o.status)) NOT IN ('cancelled', 'canceled')),
raw_top AS (
    SELECT em FROM (SELECT customer_id, em, sum(total_amount) AS s
                    FROM base GROUP BY customer_id, em ORDER BY s DESC LIMIT 100) x),
merged_top AS (
    SELECT em FROM base GROUP BY em ORDER BY sum(total_amount) DESC LIMIT 100)
SELECT (SELECT count(*) FROM merged_top m
         WHERE NOT EXISTS (SELECT 1 FROM raw_top r WHERE r.em = m.em))    AS in_merged_top100_but_missing_from_raw,
       (SELECT count(*) FROM raw_top r
         WHERE NOT EXISTS (SELECT 1 FROM merged_top m WHERE m.em = r.em)) AS in_raw_top100_but_not_merged;

\echo '=== E1. stock counts vs movement log'
WITH m AS (
    SELECT p.product_id, p.stock_quantity, coalesce(l.moved, 0) AS moved
    FROM products p
    LEFT JOIN (SELECT product_id, sum(change_qty) AS moved
               FROM inventory_log GROUP BY product_id) l ON l.product_id = p.product_id)
SELECT count(*) FILTER (WHERE stock_quantity <> moved) AS products_mismatched,
       sum(stock_quantity - moved) FILTER (WHERE stock_quantity <> moved) AS net_units_off,
       sum(abs(stock_quantity - moved)) AS gross_units_off,
       count(*) FILTER (WHERE stock_quantity < 0) AS negative_stock_products
FROM m;

\echo '=== E2. do duplicate / post-cutoff log rows explain the stock mismatches?'
WITH ranked AS (
    SELECT l.*, row_number() OVER (PARTITION BY product_id, change_qty, reason, created_at
                                   ORDER BY log_id) AS rn
    FROM inventory_log l),
variants AS (
    SELECT 'raw' AS vname, product_id, change_qty FROM ranked
    UNION ALL SELECT 'dedup', product_id, change_qty FROM ranked WHERE rn = 1
    UNION ALL SELECT 'dedup + before 2026-09-01', product_id, change_qty
              FROM ranked WHERE rn = 1 AND created_at < timestamp '2026-09-01'),
per AS (SELECT vname, product_id, sum(change_qty) AS moved FROM variants GROUP BY vname, product_id)
SELECT vv.vname, count(*) FILTER (WHERE p.stock_quantity <> coalesce(per.moved, 0)) AS products_mismatched
FROM (VALUES ('raw'), ('dedup'), ('dedup + before 2026-09-01')) vv(vname)
CROSS JOIN products p
LEFT JOIN per ON per.vname = vv.vname AND per.product_id = p.product_id
GROUP BY vv.vname ORDER BY 2 DESC;

\echo '=== F1. order totals that disagree with their lines: with / without a bad line'
WITH bad AS (
    SELECT DISTINCT order_id FROM order_items
    WHERE unit_price IS NULL OR unit_price <= 0 OR quantity >= 999),
l AS (SELECT order_id, sum(quantity * unit_price) AS lt FROM order_items GROUP BY order_id)
SELECT (b.order_id IS NOT NULL) AS order_has_bad_line, count(*) AS orders,
       round(sum(o.total_amount - l.lt)) AS net_diff,
       round(sum(abs(o.total_amount - l.lt))) AS gross_diff
FROM orders o
JOIN l ON l.order_id = o.order_id
LEFT JOIN bad b ON b.order_id = o.order_id
WHERE abs(o.total_amount - l.lt) > 0.01
GROUP BY 1 ORDER BY 1;

\echo '=== F2. orders with no usable line total (all line prices null)'
SELECT count(*) AS orders_where_line_total_is_null
FROM orders o
JOIN (SELECT order_id, sum(quantity * unit_price) AS lt FROM order_items GROUP BY order_id) l
  ON l.order_id = o.order_id
WHERE l.lt IS NULL;

\echo '=== F3. the absurd quantities and what total_amount says about those orders'
SELECT i.order_id, i.quantity, i.unit_price, o.total_amount, o.status
FROM order_items i JOIN orders o ON o.order_id = i.order_id
WHERE i.quantity >= 999 ORDER BY i.order_id;

\echo '=== G1. orders after the data cliff (2026-09-01 onward)'
SELECT count(*) AS orders, round(sum(total_amount)) AS value,
       count(*) FILTER (WHERE order_date > timestamp '2026-11-24') AS dated_after_today,
       min(order_date) AS earliest, max(order_date) AS latest
FROM orders WHERE order_date >= timestamp '2026-09-01';

\echo '=== G2. daily order volume around the cliff'
SELECT order_date::date AS day, count(*) AS orders
FROM orders
WHERE order_date >= timestamp '2026-08-26' AND order_date < timestamp '2026-09-08'
GROUP BY 1 ORDER BY 1;

\echo '=== G3. daily volume: average of last 30 normal days, and peak day ever'
SELECT round(count(*) / 30.0) AS avg_orders_per_day_aug
FROM orders WHERE order_date >= timestamp '2026-08-02' AND order_date < timestamp '2026-09-01'
UNION ALL
SELECT max(n) FROM (SELECT count(*) AS n FROM orders GROUP BY order_date::date) d;

\echo '=== H. the odd categories (id 9000 and up) and what sits in them'
SELECT c.category_id, c.category_name, c.parent_id,
       count(p.product_id) AS products, coalesce(sum(p.stock_quantity), 0) AS stock
FROM categories c LEFT JOIN products p ON p.category_id = c.category_id
WHERE c.category_id >= 9000
GROUP BY 1, 2, 3 ORDER BY 1;
