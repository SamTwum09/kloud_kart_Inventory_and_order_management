-- 05_category_rollup.sql: Stage 5. Safe to re-run.
\timing on

ALTER TABLE report_settings ADD COLUMN IF NOT EXISTS low_stock_threshold int NOT NULL DEFAULT 10;

-- 1. Every category paired with every ancestor, with its distance.
--    No depth is hard-coded; the CYCLE clause stops a loop instead of following it.
CREATE OR REPLACE VIEW category_closure AS
WITH RECURSIVE up AS (
    SELECT category_id AS descendant_id, category_id AS ancestor_id, 0 AS depth
    FROM categories
    UNION ALL
    SELECT u.descendant_id, c.parent_id, u.depth + 1
    FROM up u
    JOIN categories c ON c.category_id = u.ancestor_id
    WHERE c.parent_id IS NOT NULL
) CYCLE ancestor_id SET is_cycle USING walk
SELECT up.descendant_id, up.ancestor_id, up.depth
FROM up
JOIN categories a ON a.category_id = up.ancestor_id   -- drops ghost parents that do not exist
WHERE NOT up.is_cycle;

-- 2. Roll-up: products in each category AND everything beneath it.
CREATE OR REPLACE VIEW low_stock_rollup AS
SELECT a.category_id, a.category_name,
       count(p.product_id)                                       AS products_in_branch,
       count(p.product_id) FILTER (WHERE p.stock_quantity < t.th) AS low_stock_products,
       count(p.product_id) FILTER (WHERE p.stock_quantity <= 0)   AS out_of_stock_products,
       coalesce(sum(p.stock_quantity), 0)                         AS units_in_branch
FROM categories a
JOIN category_closure cc ON cc.ancestor_id = a.category_id
LEFT JOIN products p     ON p.category_id = cc.descendant_id
CROSS JOIN (SELECT low_stock_threshold AS th FROM report_settings WHERE id = 1) t
GROUP BY a.category_id, a.category_name, t.th;

-- 3. The tree as Nana reads it: indented by level, from the top-level categories down.
CREATE OR REPLACE VIEW low_stock_by_category AS
WITH RECURSIVE down AS (
    SELECT category_id, category_name, 0 AS level, category_name::text AS path
    FROM categories WHERE parent_id IS NULL
    UNION ALL
    SELECT c.category_id, c.category_name, d.level + 1, d.path || ' > ' || c.category_name
    FROM categories c JOIN down d ON c.parent_id = d.category_id
) CYCLE category_id SET is_cycle USING seen
SELECT d.level, d.path, r.category_id, r.products_in_branch, r.low_stock_products,
       r.out_of_stock_products, r.units_in_branch
FROM down d JOIN low_stock_rollup r ON r.category_id = d.category_id
WHERE NOT d.is_cycle;

-- 4. Categories that cannot be reached from any top-level category.
CREATE OR REPLACE VIEW category_problems AS
SELECT c.category_id, c.category_name, c.parent_id,
       CASE WHEN c.parent_id IS NOT NULL
             AND NOT EXISTS (SELECT 1 FROM categories p WHERE p.category_id = c.parent_id)
            THEN 'parent does not exist'
            WHEN EXISTS (SELECT 1 FROM category_closure cc
                         JOIN categories a ON a.category_id = cc.ancestor_id
                         WHERE cc.descendant_id = c.category_id
                           AND a.parent_id IS NOT NULL
                           AND NOT EXISTS (SELECT 1 FROM categories p WHERE p.category_id = a.parent_id))
            THEN 'below a missing parent'
            ELSE 'in a loop (or below one)' END AS problem,
       (SELECT count(*) FROM products p WHERE p.category_id = c.category_id) AS own_products,
       (SELECT count(*) FROM products p, report_settings s
         WHERE p.category_id = c.category_id AND p.stock_quantity < s.low_stock_threshold
           AND s.id = 1) AS own_low_stock_products
FROM categories c
WHERE NOT EXISTS (
    SELECT 1 FROM category_closure cc
    JOIN categories r ON r.category_id = cc.ancestor_id AND r.parent_id IS NULL
    WHERE cc.descendant_id = c.category_id);

-- ========== CHECKS ==========
\echo '=== R1. depth: levels in the tree and categories per level (nothing hard-coded)'
SELECT level, count(*) AS categories FROM low_stock_by_category GROUP BY level ORDER BY level;

\echo '=== R2. threshold and overall low-stock total'
SELECT (SELECT low_stock_threshold FROM report_settings WHERE id = 1) AS threshold,
       count(*) AS products,
       count(*) FILTER (WHERE stock_quantity <
                        (SELECT low_stock_threshold FROM report_settings WHERE id = 1)) AS low_stock_total,
       count(*) FILTER (WHERE category_id IS NULL
         AND stock_quantity < (SELECT low_stock_threshold FROM report_settings WHERE id = 1)) AS low_stock_uncategorised
FROM products;

\echo '=== R3. no double counting: roots add up to reachable products; everything adds up to the total'
WITH th AS (SELECT low_stock_threshold AS t FROM report_settings WHERE id = 1),
roots AS (SELECT l.low_stock_products FROM low_stock_by_category l WHERE l.level = 0),
reach AS (
    SELECT count(DISTINCT p.product_id) AS n
    FROM products p, th
    WHERE p.stock_quantity < th.t
      AND EXISTS (SELECT 1 FROM category_closure cc
                  JOIN categories r ON r.category_id = cc.ancestor_id AND r.parent_id IS NULL
                  WHERE cc.descendant_id = p.category_id))
SELECT (SELECT sum(low_stock_products) FROM roots)                       AS sum_of_top_level_rollups,
       (SELECT n FROM reach)                                              AS low_stock_reachable_from_tree,
       (SELECT coalesce(sum(own_low_stock_products), 0) FROM category_problems) AS low_stock_in_unreachable,
       (SELECT count(*) FROM products p, th
         WHERE p.category_id IS NULL AND p.stock_quantity < th.t) AS low_stock_uncategorised,
       (SELECT count(*) FROM products p, th WHERE p.stock_quantity < th.t) AS low_stock_all;

\echo '=== R4. the broken branches (reported, not guessed)'
SELECT * FROM category_problems ORDER BY category_id;

\echo '=== R5. top-level categories and their direct children'
SELECT level, path, products_in_branch, low_stock_products, out_of_stock_products, units_in_branch
FROM low_stock_by_category WHERE level <= 1 ORDER BY path COLLATE "C";

\echo '=== R6. a deep branch (levels 3 and deeper), first 12'
SELECT level, path, products_in_branch, low_stock_products
FROM low_stock_by_category WHERE level >= 3 ORDER BY path COLLATE "C" LIMIT 12;

-- ========== TIMINGS ==========
\echo '=== T1. full low-stock tree, all categories'
SELECT count(*) FROM low_stock_by_category;
\echo '=== T2. top-level categories only'
SELECT count(*) FROM low_stock_by_category WHERE level = 0;
