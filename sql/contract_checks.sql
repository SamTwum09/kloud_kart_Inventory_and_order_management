-- contract_checks.sql: read-only. Added in the final review.
-- Null and range checks on the columns every figure depends on. integrity_checks.sql
-- tests relationships and spellings but not these; a NULL here silently drops a row
-- from a sum or (for stock) lets an order through. Expect 0 on every row; any other
-- number needs a decision before the figures it feeds are trusted.

SELECT * FROM (
SELECT 'products: stock_quantity is null' AS check_name,
       count(*) AS n FROM products WHERE stock_quantity IS NULL
UNION ALL SELECT 'products: price null, zero or negative',
       count(*) FROM products WHERE price IS NULL OR price <= 0
UNION ALL SELECT 'orders: status is null',
       count(*) FROM orders WHERE status IS NULL
UNION ALL SELECT 'orders: order_date is null',
       count(*) FROM orders WHERE order_date IS NULL
UNION ALL SELECT 'orders: total_amount null or negative',
       count(*) FROM orders WHERE total_amount IS NULL OR total_amount < 0
UNION ALL SELECT 'order_items: quantity null or 0',
       count(*) FROM order_items WHERE quantity IS NULL OR quantity <= 0
UNION ALL SELECT 'order_items: quantity 100 to 998 (breaks the 1-99 rule, not quarantined)',
       count(*) FROM order_items WHERE quantity BETWEEN 100 AND 998
UNION ALL SELECT 'inventory_log: change_qty or reason null',
       count(*) FROM inventory_log WHERE change_qty IS NULL OR reason IS NULL
UNION ALL SELECT 'inventory_log: reason outside the known set (sale/restock/return/correction/damage/stock_take)',
       count(*) FROM inventory_log
       WHERE reason NOT IN ('sale', 'restock', 'return', 'correction', 'damage', 'stock_take')
UNION ALL SELECT 'customers: email null or blank',
       count(*) FROM customers WHERE coalesce(btrim(email), '') = ''
) AS checks
ORDER BY check_name COLLATE "C";
