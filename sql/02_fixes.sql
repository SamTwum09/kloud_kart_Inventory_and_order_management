-- 02_fixes.sql: Stage 2. Non-destructive. Safe to re-run.

-- 1. Clean order status. Original column kept; new column is computed.
ALTER TABLE orders ADD COLUMN IF NOT EXISTS status_clean text
    GENERATED ALWAYS AS (
        CASE lower(btrim(status))
            WHEN 'complete' THEN 'completed'
            WHEN 'canceled' THEN 'cancelled'
            ELSE lower(btrim(status))
        END) STORED;

DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'orders_status_clean_valid') THEN
        ALTER TABLE orders ADD CONSTRAINT orders_status_clean_valid
            CHECK (status_clean IN ('completed','shipped','pending','refunded','cancelled'));
    END IF;
END $$;

-- 2. Quarantine the rows that point at nothing (kept, not deleted).
--    These are a snapshot of the load: a re-run does not refresh them. New
--    faults are caught by the rules in step 3 and counted by integrity_checks.sql.
CREATE TABLE IF NOT EXISTS quarantine_orders_no_customer AS
    SELECT o.* FROM orders o
    WHERE NOT EXISTS (SELECT 1 FROM customers c WHERE c.customer_id = o.customer_id);

CREATE TABLE IF NOT EXISTS quarantine_items_no_order AS
    SELECT i.* FROM order_items i
    WHERE NOT EXISTS (SELECT 1 FROM orders o WHERE o.order_id = i.order_id);

CREATE TABLE IF NOT EXISTS quarantine_log_no_product AS
    SELECT l.* FROM inventory_log l
    WHERE NOT EXISTS (SELECT 1 FROM products p WHERE p.product_id = l.product_id);

CREATE TABLE IF NOT EXISTS quarantine_bad_lines AS
    SELECT i.* FROM order_items i
    WHERE i.unit_price IS NULL OR i.unit_price <= 0 OR i.quantity >= 999;

CREATE TABLE IF NOT EXISTS quarantine_future_orders AS
    SELECT * FROM orders WHERE order_date >= timestamp '2026-09-01';

-- 3. Rules for new rows. NOT VALID = enforced from now on; the known bad rows
--    stay visible in the quarantine tables instead of blocking the change.
DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'orders_customer_fk') THEN
        ALTER TABLE orders ADD CONSTRAINT orders_customer_fk
            FOREIGN KEY (customer_id) REFERENCES customers(customer_id) NOT VALID;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'order_items_order_fk') THEN
        ALTER TABLE order_items ADD CONSTRAINT order_items_order_fk
            FOREIGN KEY (order_id) REFERENCES orders(order_id) NOT VALID;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'order_items_product_fk') THEN
        ALTER TABLE order_items ADD CONSTRAINT order_items_product_fk
            FOREIGN KEY (product_id) REFERENCES products(product_id) NOT VALID;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'inventory_log_product_fk') THEN
        ALTER TABLE inventory_log ADD CONSTRAINT inventory_log_product_fk
            FOREIGN KEY (product_id) REFERENCES products(product_id) NOT VALID;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'products_category_fk') THEN
        ALTER TABLE products ADD CONSTRAINT products_category_fk
            FOREIGN KEY (category_id) REFERENCES categories(category_id) NOT VALID;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'orders_status_not_null') THEN
        -- The status rule above lets NULL through (a CHECK on NULL is not false).
        ALTER TABLE orders ADD CONSTRAINT orders_status_not_null
            CHECK (status IS NOT NULL) NOT VALID;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'inventory_log_reason_known') THEN
        -- reason was free text; every existing row already uses one of these six
        ALTER TABLE inventory_log ADD CONSTRAINT inventory_log_reason_known
            CHECK (reason IS NOT NULL
                   AND reason IN ('sale', 'restock', 'return', 'correction', 'damage', 'stock_take')) NOT VALID;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'order_items_quantity_sane') THEN
        ALTER TABLE order_items ADD CONSTRAINT order_items_quantity_sane
            CHECK (quantity > 0 AND quantity < 100) NOT VALID;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'order_items_price_positive') THEN
        ALTER TABLE order_items ADD CONSTRAINT order_items_price_positive
            CHECK (unit_price IS NOT NULL AND unit_price > 0) NOT VALID;
    END IF;
END $$;

-- 4. Stock reconciliation view: the 144 products whose count disagrees with
--    the trail, for a physical count. Nothing is overwritten.
CREATE OR REPLACE VIEW stock_reconciliation AS
SELECT p.product_id, p.product_name, p.stock_quantity,
       coalesce(l.moved, 0)                       AS trail_total,
       p.stock_quantity - coalesce(l.moved, 0)    AS gap,
       coalesce(n.has_unapplied_recount, false)   AS has_unapplied_recount
FROM products p
LEFT JOIN (SELECT product_id, sum(change_qty) AS moved
           FROM inventory_log GROUP BY product_id) l ON l.product_id = p.product_id
LEFT JOIN (SELECT product_id, true AS has_unapplied_recount
           FROM inventory_log WHERE note = 'recount, not applied'
           GROUP BY product_id) n ON n.product_id = p.product_id
WHERE p.stock_quantity <> coalesce(l.moved, 0);

\echo '=== check: clean status counts'
SELECT status_clean, count(*) FROM orders GROUP BY 1 ORDER BY 1;
\echo '=== check: quarantine table sizes'
SELECT 'no_customer' AS q, count(*) FROM quarantine_orders_no_customer
UNION ALL SELECT 'items_no_order', count(*) FROM quarantine_items_no_order
UNION ALL SELECT 'log_no_product', count(*) FROM quarantine_log_no_product
UNION ALL SELECT 'bad_lines', count(*) FROM quarantine_bad_lines
UNION ALL SELECT 'future_orders', count(*) FROM quarantine_future_orders;
\echo '=== check: reconciliation view'
SELECT count(*) AS products_listed, sum(gap) AS net_gap FROM stock_reconciliation;
