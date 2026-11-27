\timing on

\echo '=== N1. brute force: a separate recursive walk for every category, run 1'
SELECT count(*) AS categories, sum(low) AS low_stock_total FROM (
  SELECT c.category_id,
    (SELECT count(*) FROM products p
      WHERE p.stock_quantity < (SELECT low_stock_threshold FROM report_settings WHERE id = 1)
        AND p.category_id IN (
          WITH RECURSIVE sub AS (
            SELECT category_id FROM categories WHERE category_id = c.category_id
            UNION ALL
            SELECT k.category_id FROM categories k JOIN sub s ON k.parent_id = s.category_id
          ) CYCLE category_id SET is_cycle USING path
          SELECT category_id FROM sub WHERE NOT is_cycle)) AS low
  FROM categories c) x;

\echo '=== N1. brute force, run 2'
SELECT count(*) AS categories, sum(low) AS low_stock_total FROM (
  SELECT c.category_id,
    (SELECT count(*) FROM products p
      WHERE p.stock_quantity < (SELECT low_stock_threshold FROM report_settings WHERE id = 1)
        AND p.category_id IN (
          WITH RECURSIVE sub AS (
            SELECT category_id FROM categories WHERE category_id = c.category_id
            UNION ALL
            SELECT k.category_id FROM categories k JOIN sub s ON k.parent_id = s.category_id
          ) CYCLE category_id SET is_cycle USING path
          SELECT category_id FROM sub WHERE NOT is_cycle)) AS low
  FROM categories c) x;

\echo '=== N2. the delivered rollup: one walk, then a join (same totals expected), run 1'
SELECT count(*) AS categories, sum(low_stock_products) AS low_stock_total FROM low_stock_rollup;
\echo '=== N2. delivered rollup, run 2'
SELECT count(*) AS categories, sum(low_stock_products) AS low_stock_total FROM low_stock_rollup;
\echo '=== N2. delivered rollup, run 3'
SELECT count(*) AS categories, sum(low_stock_products) AS low_stock_total FROM low_stock_rollup;

\echo '=== N3. textbook recursive walk with NO loop guard, starting at category 9001 (capped at 3 seconds)'
SET statement_timeout = '3s';
WITH RECURSIVE sub AS (
  SELECT category_id FROM categories WHERE category_id = 9001
  UNION ALL
  SELECT k.category_id FROM categories k JOIN sub s ON k.parent_id = s.category_id
) SELECT count(*) FROM sub;
RESET statement_timeout;

\echo '=== N4. walk down from the top-level categories only (no loop guard needed): what it can see'
WITH RECURSIVE down AS (
  SELECT category_id FROM categories WHERE parent_id IS NULL
  UNION ALL
  SELECT k.category_id FROM categories k JOIN down d ON k.parent_id = d.category_id)
SELECT count(*) AS products_it_sees,
       count(*) FILTER (WHERE p.stock_quantity < (SELECT low_stock_threshold FROM report_settings WHERE id = 1)) AS low_stock_it_sees,
       (SELECT count(*) FROM products WHERE stock_quantity < (SELECT low_stock_threshold FROM report_settings WHERE id = 1)) AS low_stock_really
FROM products p JOIN down d ON d.category_id = p.category_id;

\echo '=== N5. fixed-depth joins: low-stock products by how deep their category sits (level 0 = top)'
WITH roots AS (SELECT category_id FROM categories WHERE parent_id IS NULL),
lvl AS (SELECT cc.descendant_id AS category_id, cc.depth AS level
        FROM category_closure cc JOIN roots r ON r.category_id = cc.ancestor_id)
SELECT l.level, count(*) AS products,
       count(*) FILTER (WHERE p.stock_quantity < (SELECT low_stock_threshold FROM report_settings WHERE id = 1)) AS low_stock_products
FROM products p JOIN lvl l ON l.category_id = p.category_id
GROUP BY l.level ORDER BY l.level;
