\echo '--- before'
SELECT (SELECT stock_quantity FROM products WHERE product_id = 5001) AS stock_5001,
       (SELECT count(*) FROM orders) AS orders, (SELECT count(*) FROM inventory_log) AS log_rows;
BEGIN;
SELECT * FROM place_order(100001, 5001, 2);
\echo '--- inside the transaction (stock 2 lower, one more order, one more trail row)'
SELECT (SELECT stock_quantity FROM products WHERE product_id = 5001) AS stock_5001,
       (SELECT count(*) FROM orders) AS orders, (SELECT count(*) FROM inventory_log) AS log_rows;
ROLLBACK;
\echo '--- after rollback (must equal before)'
SELECT (SELECT stock_quantity FROM products WHERE product_id = 5001) AS stock_5001,
       (SELECT count(*) FROM orders) AS orders, (SELECT count(*) FROM inventory_log) AS log_rows;
