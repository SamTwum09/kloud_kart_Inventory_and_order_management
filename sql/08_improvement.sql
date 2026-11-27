-- 08_improvement.sql: improvement beyond the brief. Days of stock cover. Safe to re-run.
\timing on

ALTER TABLE report_settings
    ADD COLUMN IF NOT EXISTS velocity_days      int NOT NULL DEFAULT 30,
    ADD COLUMN IF NOT EXISTS urgent_cover_days  int NOT NULL DEFAULT 7,
    ADD COLUMN IF NOT EXISTS low_cover_days     int NOT NULL DEFAULT 14,
    ADD COLUMN IF NOT EXISTS target_cover_days  int NOT NULL DEFAULT 30;

DROP VIEW IF EXISTS restock_priority_by_value;   -- created in 08_improvement_value.sql, depends on product_cover
DROP VIEW IF EXISTS at_risk_by_category;
DROP VIEW IF EXISTS restock_priority;
DROP VIEW IF EXISTS product_cover;

-- 1. Days of cover for every product.
CREATE VIEW product_cover AS
WITH s AS (SELECT * FROM report_settings WHERE id = 1),
sales AS (
    SELECT l.product_id, sum(-l.change_qty) AS units_sold
    FROM inventory_log l CROSS JOIN s
    WHERE l.reason = 'sale'
      AND l.created_at >= (s.as_of_date - (s.velocity_days - 1))
      AND l.created_at <  (s.as_of_date + 1)
    GROUP BY l.product_id),
base AS (
    SELECT p.product_id, p.product_name, p.category_id, p.stock_quantity,
           coalesce(sa.units_sold, 0) AS units_sold_window,
           round(coalesce(sa.units_sold, 0)::numeric / s.velocity_days, 2) AS daily_rate,
           CASE WHEN coalesce(sa.units_sold, 0) > 0
                THEN round(greatest(p.stock_quantity, 0)::numeric
                           / (sa.units_sold::numeric / s.velocity_days), 1) END AS days_cover,
           s.urgent_cover_days AS u, s.low_cover_days AS lo, s.target_cover_days AS t,
           s.velocity_days AS vd
    FROM products p CROSS JOIN s
    LEFT JOIN sales sa ON sa.product_id = p.product_id)
SELECT product_id, product_name, category_id, stock_quantity,
       units_sold_window, daily_rate, days_cover,
       -- 'sold out' is tested first: a product sold out for 30+ days cannot sell,
       -- so its silence says nothing about demand (decision 30)
       CASE WHEN stock_quantity <= 0                             THEN 'sold out'
            WHEN units_sold_window = 0                           THEN 'no recent sales'
            WHEN days_cover < u                                  THEN 'urgent'
            WHEN days_cover < lo                                 THEN 'low'
            ELSE 'ok' END AS cover_status,
       CASE WHEN units_sold_window > 0
            THEN greatest(0, ceil(units_sold_window::numeric / vd * t - greatest(stock_quantity, 0)))::int
            END AS suggested_reorder_qty
FROM base;

-- 2. The short list: who runs out first.
CREATE VIEW restock_priority AS
SELECT product_id, product_name, category_id, stock_quantity, units_sold_window,
       daily_rate, days_cover, cover_status, suggested_reorder_qty
FROM product_cover
WHERE cover_status IN ('sold out', 'urgent', 'low')
ORDER BY CASE cover_status WHEN 'sold out' THEN 0 WHEN 'urgent' THEN 1 ELSE 2 END,
         days_cover NULLS FIRST, units_sold_window DESC;

-- 3. Products running out soon, rolled up through the category tree.
CREATE VIEW at_risk_by_category AS
SELECT l.level, l.path, l.category_id,
       count(*) FILTER (WHERE pc.cover_status = 'sold out') AS sold_out,
       count(*) FILTER (WHERE pc.cover_status = 'urgent')   AS urgent,
       count(*) FILTER (WHERE pc.cover_status = 'low')      AS low,
       count(pc.product_id)                                 AS products_in_branch
FROM low_stock_by_category l
JOIN category_closure cc ON cc.ancestor_id = l.category_id
LEFT JOIN product_cover pc ON pc.category_id = cc.descendant_id
GROUP BY l.level, l.path, l.category_id;

-- ========== CHECKS ==========
\echo '=== K1. products by cover status'
SELECT cover_status, count(*) AS products FROM product_cover GROUP BY 1 ORDER BY 2 DESC;

\echo '=== K2. flat rule (stock < 10) vs days-of-cover rule: where they agree and disagree'
SELECT (stock_quantity < 10) AS flagged_by_flat_rule,
       (cover_status IN ('sold out','urgent','low')) AS flagged_by_cover_rule,
       count(*) AS products,
       count(*) FILTER (WHERE cover_status = 'no recent sales') AS of_which_no_recent_sales
FROM product_cover GROUP BY 1, 2 ORDER BY 1 DESC, 2 DESC;

\echo '=== K3. top 15 to restock first'
SELECT product_id, product_name, stock_quantity, units_sold_window AS sold_30d,
       days_cover, cover_status, suggested_reorder_qty
FROM restock_priority LIMIT 15;

\echo '=== K4. at-risk by top-level category'
SELECT path, sold_out, urgent, low, products_in_branch
FROM at_risk_by_category WHERE level = 0 ORDER BY path COLLATE "C";

\echo '=== K5. sanity: window used and sales counted'
SELECT (SELECT as_of_date FROM report_settings WHERE id = 1) AS as_of,
       (SELECT sum(units_sold_window) FROM product_cover) AS units_sold_in_window,
       (SELECT count(*) FROM product_cover WHERE units_sold_window > 0) AS products_with_sales;

-- ========== TIMINGS ==========
\echo '=== T1. the restock list, all rows'
SELECT count(*) FROM restock_priority;
\echo '=== T2. the category roll-up, all rows'
SELECT count(*) FROM at_risk_by_category;
