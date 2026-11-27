-- 10_costing_money.sql: not part of run_all.sql; run it on its own after the build. Puts a rough money value
-- on the findings that had only a count (F-01, F-03, F-07, F-09, and the status understatement in F-02).
-- Stock is valued at list price, which overstates what Kloud Kart paid for it. Amounts are in the
-- currency of the order totals (the data does not name one).
-- Needs 02_fixes.sql (reads the quarantine_* tables). Read-only. Safe to re-run.
-- The table in data_findings.md quotes these results.

\echo '=== M1. stock gaps at list price'
WITH m AS (
    SELECT p.price, p.stock_quantity - coalesce(l.moved, 0) AS gap
    FROM products p
    LEFT JOIN (SELECT product_id, sum(change_qty) AS moved
               FROM inventory_log GROUP BY product_id) l USING (product_id))
SELECT count(*)                          FILTER (WHERE gap <> 0) AS products,
       sum(abs(gap))                     FILTER (WHERE gap <> 0) AS gross_units,
       round(sum(abs(gap) * price)       FILTER (WHERE gap <> 0)) AS gross_value,
       round(sum(-gap * price)           FILTER (WHERE gap < 0))  AS value_stock_below_trail
FROM m;

\echo '=== M2. below-zero products: units sold that did not exist, at list price'
SELECT count(*)                          AS products,
       sum(-stock_quantity)              AS units,
       round(sum(-stock_quantity * price)) AS refund_exposure
FROM products
WHERE stock_quantity < 0;

\echo '=== M3. loop category 9001: stock value'
SELECT count(*)                          AS products,
       sum(stock_quantity)               AS units,
       round(sum(stock_quantity * price)) AS stock_value
FROM products
WHERE category_id = 9001;

\echo '=== M4. orphan order lines'
-- value counts only lines with a believable price and quantity. Lines with no price, a zero price
-- or a quantity of 999 or more (the impossible lines of F-04, in quarantine_bad_lines) have no
-- trustworthy value, so including them would invent money. They are not hidden: the last two
-- columns count them separately.
SELECT count(*)                          AS lines,
       sum(quantity)                     AS units,
       round(sum(quantity * unit_price) FILTER (WHERE unit_price > 0 AND quantity < 999)) AS value,
       count(*) FILTER (WHERE unit_price IS NULL OR unit_price <= 0 OR quantity >= 999)
                                         AS impossible_lines_left_out_of_value,
       sum(quantity) FILTER (WHERE unit_price IS NULL OR unit_price <= 0 OR quantity >= 999)
                                         AS units_on_those_lines
FROM quarantine_items_no_order;

\echo '=== M5. orphan stock-trail rows'
SELECT count(*)                          AS rows,
       sum(-change_qty)                  AS units
FROM quarantine_log_no_product;

\echo '=== M6. sales understated by the naive status filter'
SELECT round(sum(total_amount) FILTER (WHERE clean_status(status) = 'completed')
           - sum(total_amount) FILTER (WHERE status = 'completed')) AS understated
FROM orders;
