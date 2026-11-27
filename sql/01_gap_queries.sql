-- 01_gap_queries.sql: Stage 1 (diagnosis). Measures the 144 products whose stock count disagrees
-- with the stock trail:
-- size of the gaps, which explanations fit, the biggest cases, and whether the 14 negative-stock
-- products also have a gap.
-- Read-only. Safe to re-run.

\echo '=== I1. size of the gaps (stock minus sum of movements)'
WITH m AS (
    SELECT p.product_id, p.stock_quantity - coalesce(l.moved, 0) AS gap
    FROM products p
    LEFT JOIN (SELECT product_id, sum(change_qty) AS moved
               FROM inventory_log GROUP BY product_id) l USING (product_id))
SELECT CASE WHEN gap = 0 THEN '0 (matches)'
            WHEN gap < -40 THEN '-56 to -41'
            WHEN gap < -20 THEN '-40 to -21'
            WHEN gap < 0 THEN '-20 to -1'
            ELSE 'positive' END AS gap_bucket,
       count(*) AS products, sum(gap) AS units
FROM m GROUP BY 1 ORDER BY min(gap);   -- most negative first, the same on every server

\echo '=== I2. which explanation fits? gap products vs matching products'
WITH m AS (
    SELECT p.product_id, p.stock_quantity - coalesce(l.moved, 0) AS gap
    FROM products p
    LEFT JOIN (SELECT product_id, sum(change_qty) AS moved
               FROM inventory_log GROUP BY product_id) l USING (product_id))
SELECT (gap <> 0) AS has_gap,
       count(*) AS products,
       count(*) FILTER (WHERE EXISTS (SELECT 1 FROM inventory_log l
            WHERE l.product_id = m.product_id AND l.note IS NOT NULL)) AS has_any_note,
       count(*) FILTER (WHERE EXISTS (SELECT 1 FROM inventory_log l
            WHERE l.product_id = m.product_id AND l.note = 'recount, not applied')) AS has_recount_not_applied,
       count(*) FILTER (WHERE EXISTS (SELECT 1 FROM inventory_log l
            WHERE l.product_id = m.product_id AND l.reason = 'correction')) AS has_correction,
       count(*) FILTER (WHERE EXISTS (SELECT 1 FROM inventory_log l
            WHERE l.product_id = m.product_id AND l.reason = 'stock_take')) AS has_stock_take,
       count(*) FILTER (WHERE EXISTS (SELECT 1 FROM inventory_log l
            WHERE l.product_id = m.product_id AND l.reason = 'restock'
              AND l.change_qty = -m.gap)) AS gap_equals_a_restock_size,
       count(*) FILTER (WHERE EXISTS (SELECT 1 FROM inventory_log l
            WHERE l.product_id = m.product_id AND l.reason = 'sale'
              AND l.change_qty = m.gap)) AS gap_equals_a_sale_size
FROM m GROUP BY 1 ORDER BY 1;

\echo '=== I3. the 12 biggest gaps, with what the log holds for each'
WITH m AS (
    SELECT p.product_id, p.stock_quantity, p.stock_quantity - coalesce(l.moved, 0) AS gap
    FROM products p
    LEFT JOIN (SELECT product_id, sum(change_qty) AS moved
               FROM inventory_log GROUP BY product_id) l USING (product_id))
SELECT m.product_id, m.stock_quantity, m.gap,
       sum(l.change_qty) FILTER (WHERE l.reason = 'sale')       AS sales,
       sum(l.change_qty) FILTER (WHERE l.reason = 'restock')    AS restocks,
       sum(l.change_qty) FILTER (WHERE l.reason = 'return')     AS returns,
       sum(l.change_qty) FILTER (WHERE l.reason = 'correction') AS corrections,
       sum(l.change_qty) FILTER (WHERE l.reason = 'damage')     AS damage,
       count(*) AS log_rows
FROM m JOIN inventory_log l ON l.product_id = m.product_id
WHERE m.gap <> 0
GROUP BY m.product_id, m.stock_quantity, m.gap
ORDER BY m.gap LIMIT 12;

\echo '=== I4. the 14 negative-stock products: do they also have a gap?'
SELECT p.product_id, p.stock_quantity,
       p.stock_quantity - coalesce(l.moved, 0) AS gap, l.moved
FROM products p
LEFT JOIN (SELECT product_id, sum(change_qty) AS moved
           FROM inventory_log GROUP BY product_id) l USING (product_id)
WHERE p.stock_quantity < 0 ORDER BY p.product_id;
