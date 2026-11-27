-- 10_verify_claims.sql: not part of run_all.sql; run it on its own after the build. Re-checks the figures
-- quoted in data_findings.md that were not produced by the main diagnosis scripts
-- (trail row counts, orphan ids and units, price differences, duplicate-email details, the
-- total-versus-lines ratio pattern).
-- Needs 02_fixes.sql (reads the quarantine_* tables). Read-only. Safe to re-run.

\echo '=== Q1. sale vs restock rows in the stock trail (doc says 262,088 sales, 18,857 restocks)'
SELECT reason, count(*) AS rows, sum(change_qty) AS units,
       count(*) FILTER (WHERE change_qty > 0) AS positive_rows,
       count(*) FILTER (WHERE change_qty < 0) AS negative_rows
FROM inventory_log GROUP BY reason ORDER BY 2 DESC;

\echo '=== Q2. stock_take rows with a change of 0 (doc says 90)'
SELECT count(*) FROM inventory_log WHERE reason = 'stock_take' AND change_qty = 0;

\echo '=== Q3. orphan stock-trail rows: distinct product ids (doc says 111) and ids range'
SELECT count(*) AS rows, count(DISTINCT product_id) AS distinct_ids,
       min(product_id) AS min_id, max(product_id) AS max_id
FROM quarantine_log_no_product;

\echo '=== Q4. orphan order lines: units (earlier profiling said 968)'
SELECT count(*) AS lines, sum(quantity) AS units FROM quarantine_items_no_order;

\echo '=== Q5. order lines whose price differs from the list price (doc says 3,964)'
SELECT count(*) AS lines_price_differs
FROM order_items i JOIN products p ON p.product_id = i.product_id
WHERE i.unit_price IS NOT NULL AND i.unit_price > 0 AND abs(i.unit_price - p.price) > 0.01;

\echo '=== Q6. duplicate-email groups that differ only in capitals (doc says 128)'
SELECT count(*) AS groups_only_capitals_differ FROM (
    SELECT lower(btrim(email)) AS e
    FROM customers GROUP BY 1
    HAVING count(*) > 1 AND count(DISTINCT btrim(email)) > 1) x;

\echo '=== Q7. duplicate-email groups: same phone or different phone'
SELECT count(*) AS groups,
       count(*) FILTER (WHERE phones = 1) AS same_phone,
       count(*) FILTER (WHERE phones > 1) AS different_phones
FROM (SELECT lower(btrim(email)) AS e, count(DISTINCT phone) AS phones
      FROM customers GROUP BY 1 HAVING count(*) > 1) x;

\echo '=== Q8. the ratio pattern: total_amount / line total for the 2,124 orders with no bad line'
SELECT round((o.total_amount / l.lt)::numeric, 2) AS ratio, count(*) AS orders
FROM orders o
JOIN (SELECT order_id, sum(quantity * unit_price) AS lt FROM order_items GROUP BY order_id) l
  ON l.order_id = o.order_id
WHERE abs(o.total_amount - l.lt) > 0.01 AND l.lt > 0
  AND NOT EXISTS (SELECT 1 FROM quarantine_bad_lines b WHERE b.order_id = o.order_id)
GROUP BY 1 ORDER BY 2 DESC LIMIT 10;

\echo '=== Q9. products in the loop category and their stock (doc says 6 products, 440 units)'
SELECT count(*) AS products, sum(stock_quantity) AS units FROM products WHERE category_id = 9001;

\echo '=== Q10. the 40 post-cutoff trail rows by reason'
SELECT reason, count(*) FROM inventory_log WHERE created_at >= timestamp '2026-09-01' GROUP BY 1;
