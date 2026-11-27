-- 01_contract_checks.sql: Stage 1 (diagnosis), read-only. Added in the final review.
-- The data contract every figure depends on, one row per check, with what is expected:
--   * Null and range checks. A NULL silently drops a row from a sum or (for stock) lets an order
--     through. Expected 0; any other number needs a decision before the figures it feeds are trusted.
--   * Duplicate checks. These match findings already reported, so their expected value names the
--     finding and the decision taken, instead of 0.
--
-- The rules these checks test, and where each is enforced for new rows:
--   * Order quantity is 1 to 99 (decision 7: real orders top out at 10; the corrupt rows are 999
--     and 9,999). Enforced by order_items_quantity_sane in 02_fixes.sql. Quantities of 999 or more
--     are the known corrupt rows (quarantine_bad_lines); 100 to 998 would be a new kind of fault.
--   * Prices are positive; stock, status, dates and totals are present; trail reasons are one of
--     six known values. Enforced in 02_fixes.sql and 03_place_order.sql (see schema_changes.md).

SELECT * FROM (
-- null and range checks: expected 0
SELECT 'products: stock_quantity is null' AS check_name,
       count(*) AS n, '0' AS expected
FROM products WHERE stock_quantity IS NULL
UNION ALL SELECT 'products: price null, zero or negative',
       count(*), '0'
FROM products WHERE price IS NULL OR price <= 0
UNION ALL SELECT 'orders: status is null',
       count(*), '0'
FROM orders WHERE status IS NULL
UNION ALL SELECT 'orders: order_date is null',
       count(*), '0'
FROM orders WHERE order_date IS NULL
UNION ALL SELECT 'orders: total_amount null or negative',
       count(*), '0'
FROM orders WHERE total_amount IS NULL OR total_amount < 0
UNION ALL SELECT 'order_items: quantity null or 0',
       count(*), '0'
FROM order_items WHERE quantity IS NULL OR quantity <= 0
UNION ALL SELECT 'order_items: quantity 100 to 998 (outside the 1-99 rule, not a known corrupt row)',
       count(*), '0'
FROM order_items WHERE quantity BETWEEN 100 AND 998
UNION ALL SELECT 'inventory_log: change_qty or reason null',
       count(*), '0'
FROM inventory_log WHERE change_qty IS NULL OR reason IS NULL
UNION ALL SELECT 'inventory_log: reason outside the six known values',
       count(*), '0'
FROM inventory_log
WHERE reason NOT IN ('sale', 'restock', 'return', 'correction', 'damage', 'stock_take')
UNION ALL SELECT 'customers: email null or blank',
       count(*), '0'
FROM customers WHERE coalesce(btrim(email), '') = ''

-- duplicate checks: expected values are reported findings with a recorded decision
UNION ALL SELECT 'customers: email used by more than one account (groups)',
       count(*), 'known: F-05, flagged not merged (decision 17)'
FROM (SELECT 1 FROM customers GROUP BY lower(btrim(email)) HAVING count(*) > 1) d
UNION ALL SELECT 'order_items: same product twice in one order (pairs)',
       count(*), 'known: judged legitimate (data_findings, looked wrong)'
FROM (SELECT 1 FROM order_items GROUP BY order_id, product_id HAVING count(*) > 1) d
) AS checks
ORDER BY check_name COLLATE "C";
