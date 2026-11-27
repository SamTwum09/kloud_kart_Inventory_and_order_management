-- integrity_checks.sql: one row per check. Re-run after every change.
-- kind = which missing guarantee would have prevented the fault.

SELECT * FROM (
SELECT 'products: negative stock' AS check_name, 'CHECK' AS kind, count(*) AS n
FROM products WHERE stock_quantity < 0

UNION ALL SELECT 'products: no category (null, may be deliberate)', 'NULL', count(*)
FROM products WHERE category_id IS NULL

UNION ALL SELECT 'products: category does not exist', 'FOREIGN KEY', count(*)
FROM products p LEFT JOIN categories c ON c.category_id = p.category_id
WHERE p.category_id IS NOT NULL AND c.category_id IS NULL

UNION ALL SELECT 'categories: parent does not exist', 'FOREIGN KEY', count(*)
FROM categories c LEFT JOIN categories p ON p.category_id = c.parent_id
WHERE c.parent_id IS NOT NULL AND p.category_id IS NULL

UNION ALL SELECT 'categories: member of a cycle', 'TREE RULE', count(*) FROM (
    WITH RECURSIVE walk AS (
        SELECT category_id AS start_id, parent_id AS cur
        FROM categories WHERE parent_id IS NOT NULL
        UNION ALL
        SELECT w.start_id, c.parent_id
        FROM walk w JOIN categories c ON c.category_id = w.cur
        WHERE c.parent_id IS NOT NULL
    ) CYCLE cur SET is_cycle USING path   -- stops at a repeat, no fixed depth
    SELECT DISTINCT start_id FROM walk WHERE cur = start_id
) cyc

UNION ALL SELECT 'orders: customer does not exist', 'FOREIGN KEY', count(*)
FROM orders o LEFT JOIN customers c ON c.customer_id = o.customer_id
WHERE o.customer_id IS NOT NULL AND c.customer_id IS NULL

UNION ALL SELECT 'orders: customer is null', 'NOT NULL', count(*)
FROM orders WHERE customer_id IS NULL

UNION ALL SELECT 'orders: dated after 2026-08-31 (data ends then)', 'CHECK', count(*)
FROM orders WHERE order_date >= timestamp '2026-09-01'

UNION ALL SELECT 'orders: distinct raw status spellings', 'CHECK', count(DISTINCT status)
FROM orders

UNION ALL SELECT 'orders: distinct statuses after cleaning', 'CHECK', count(DISTINCT
    CASE lower(btrim(status)) WHEN 'complete' THEN 'completed'
                              WHEN 'canceled' THEN 'cancelled'
                              ELSE lower(btrim(status)) END)
FROM orders

UNION ALL SELECT 'orders: total_amount differs from sum of lines (>0.01)', 'RULE', count(*)
FROM orders o
JOIN (SELECT order_id, sum(quantity * unit_price) AS line_total
      FROM order_items GROUP BY order_id) l ON l.order_id = o.order_id
WHERE abs(o.total_amount - l.line_total) > 0.01

UNION ALL SELECT 'orders: no order lines at all', 'FOREIGN KEY', count(*)
FROM orders o WHERE NOT EXISTS (SELECT 1 FROM order_items i WHERE i.order_id = o.order_id)

UNION ALL SELECT 'order_items: order does not exist', 'FOREIGN KEY', count(*)
FROM order_items i LEFT JOIN orders o ON o.order_id = i.order_id
WHERE o.order_id IS NULL

UNION ALL SELECT 'order_items: product does not exist', 'FOREIGN KEY', count(*)
FROM order_items i LEFT JOIN products p ON p.product_id = i.product_id
WHERE p.product_id IS NULL

UNION ALL SELECT 'order_items: quantity 999 or more', 'CHECK', count(*)
FROM order_items WHERE quantity >= 999

UNION ALL SELECT 'order_items: unit_price null', 'NOT NULL', count(*)
FROM order_items WHERE unit_price IS NULL

UNION ALL SELECT 'order_items: unit_price zero or negative', 'CHECK', count(*)
FROM order_items WHERE unit_price <= 0

UNION ALL SELECT 'order_items: same product twice in one order (rows)', 'UNIQUE?', count(*)
FROM (SELECT 1 FROM order_items GROUP BY order_id, product_id HAVING count(*) > 1) d

UNION ALL SELECT 'customers: email groups used more than once', 'UNIQUE', count(*)
FROM (SELECT 1 FROM customers GROUP BY lower(btrim(email)) HAVING count(*) > 1) d

UNION ALL SELECT 'customers: rows inside those duplicate groups', 'UNIQUE', coalesce(sum(n), 0)
FROM (SELECT count(*) AS n FROM customers
      GROUP BY lower(btrim(email)) HAVING count(*) > 1) d

UNION ALL SELECT 'inventory_log: product does not exist', 'FOREIGN KEY', count(*)
FROM inventory_log l LEFT JOIN products p ON p.product_id = l.product_id
WHERE p.product_id IS NULL

UNION ALL SELECT 'inventory_log: repeated identical rows (extra copies)', 'UNIQUE', count(*)
FROM (SELECT row_number() OVER (PARTITION BY product_id, change_qty, reason, created_at
                                ORDER BY log_id) AS rn
      FROM inventory_log) d WHERE rn > 1

UNION ALL SELECT 'inventory_log: dated after 2026-08-31', 'CHECK', count(*)
FROM inventory_log WHERE created_at >= timestamp '2026-09-01'

UNION ALL SELECT 'products: stock differs from sum of movements', 'RULE', count(*)
FROM products p
LEFT JOIN (SELECT product_id, sum(change_qty) AS moved
           FROM inventory_log GROUP BY product_id) l ON l.product_id = p.product_id
WHERE p.stock_quantity <> coalesce(l.moved, 0)

) AS checks
ORDER BY check_name COLLATE "C";   -- same order on every server
