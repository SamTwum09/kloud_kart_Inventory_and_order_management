-- 07_audit_trail.sql: Stage 7. Safe to re-run.
\timing on

-- 1. Restock: the only supported way to add stock.
CREATE OR REPLACE FUNCTION restock_product(
    p_product_id bigint, p_quantity integer, p_note text DEFAULT NULL
) RETURNS TABLE (success boolean, new_stock integer, message text)
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp   -- see 09_permissions.sql
AS $$
DECLARE
    v_new integer;
BEGIN
    IF p_quantity IS NULL OR p_quantity < 1 THEN
        RETURN QUERY SELECT false, NULL::integer, 'Restock quantity must be 1 or more'::text;
        RETURN;
    END IF;

    SELECT stock_quantity INTO v_new FROM products WHERE product_id = p_product_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN QUERY SELECT false, NULL::integer, 'Unknown product'::text;
        RETURN;
    END IF;
    IF v_new IS NULL THEN
        RETURN QUERY SELECT false, NULL::integer,
            'Stock level unknown: record a physical count with correct_stock first'::text;
        RETURN;
    END IF;

    UPDATE products SET stock_quantity = stock_quantity + p_quantity
    WHERE product_id = p_product_id
    RETURNING stock_quantity INTO v_new;

    INSERT INTO inventory_log (product_id, change_qty, reason, created_at, note)
    VALUES (p_product_id, p_quantity, 'restock', localtimestamp, p_note);

    RETURN QUERY SELECT true, v_new, 'Restocked'::text;
END
$$;

-- 2. Correction after a physical count. Sets stock to the counted figure AND
--    makes the trail add up to it, so an old unexplained gap is closed, with
--    the previous figures written into the note.
CREATE OR REPLACE FUNCTION correct_stock(
    p_product_id bigint, p_counted integer, p_note text DEFAULT NULL
) RETURNS TABLE (success boolean, new_stock integer, message text)
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp   -- see 09_permissions.sql
AS $$
DECLARE
    v_stock integer;
    v_trail bigint;
BEGIN
    IF p_counted IS NULL OR p_counted < 0 THEN
        RETURN QUERY SELECT false, NULL::integer, 'Counted quantity cannot be negative'::text;
        RETURN;
    END IF;

    SELECT stock_quantity INTO v_stock FROM products
    WHERE product_id = p_product_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN QUERY SELECT false, NULL::integer, 'Unknown product'::text;
        RETURN;
    END IF;

    SELECT coalesce(sum(change_qty), 0) INTO v_trail
    FROM inventory_log WHERE product_id = p_product_id;

    UPDATE products SET stock_quantity = p_counted WHERE product_id = p_product_id;

    INSERT INTO inventory_log (product_id, change_qty, reason, created_at, note)
    VALUES (p_product_id, p_counted - v_trail,
            CASE WHEN p_counted - v_trail = 0 THEN 'stock_take' ELSE 'correction' END,
            localtimestamp,
            format('physical count %s; stock was %s, trail was %s, gap was %s. %s',
                   p_counted, v_stock, v_trail, v_stock - v_trail, coalesce(p_note, '')));

    RETURN QUERY SELECT true, p_counted, 'Stock corrected to physical count'::text;
END
$$;

-- 3. The trail an auditor walks: every movement with a running balance.
--    Ordered by created_at because log_id is not chronological in the loaded data
--    (29,405 rows have ids that run backwards in time). Known limitation: the 40
--    sale rows dated after 31 Aug 2026 (F-08) sort after any correction made
--    today, so on those 40 products the balance on a new correction row is not
--    the counted figure until those dates are resolved.
CREATE OR REPLACE VIEW stock_trail AS
SELECT l.product_id, l.log_id, l.created_at, l.reason, l.change_qty, l.note,
       sum(l.change_qty) OVER (PARTITION BY l.product_id
                               ORDER BY l.created_at, l.log_id
                               ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS running_balance
FROM inventory_log l
WHERE EXISTS (SELECT 1 FROM products p WHERE p.product_id = l.product_id);

-- ========== TESTS (everything below is rolled back) ==========
\echo '=== A1. before: product 7667 is one of the 144 gap products'
SELECT product_id, stock_quantity, trail_total, gap FROM stock_reconciliation WHERE product_id = 7667;
SELECT count(*) AS products_in_reconciliation FROM stock_reconciliation;

BEGIN;
\echo '=== A2. physical count says 200 (system says 220, trail says 276)'
SELECT * FROM correct_stock(7667, 200, 'test count');

\echo '=== A3. after the count: no gap, product leaves the reconciliation view'
SELECT count(*) AS still_listed FROM stock_reconciliation WHERE product_id = 7667;
SELECT count(*) AS products_in_reconciliation FROM stock_reconciliation;

\echo '=== A4. last 3 trail rows for 7667 (the correction, with the old gap in the note)'
SELECT log_id, reason, change_qty, running_balance, note
FROM stock_trail WHERE product_id = 7667 ORDER BY created_at DESC, log_id DESC LIMIT 3;

\echo '=== A5. restock 10 units of product 5001, then sell 1 through place_order'
SELECT * FROM restock_product(5001, 10, 'test restock');
SELECT * FROM place_order(100001, 5001, 1);
SELECT log_id, reason, change_qty, running_balance, note
FROM stock_trail WHERE product_id = 5001 ORDER BY created_at DESC, log_id DESC LIMIT 3;

\echo '=== A6. refusals'
SELECT * FROM restock_product(5001, 0, 'bad');
SELECT * FROM correct_stock(5001, -5, 'bad');
SELECT * FROM restock_product(99999999, 5, 'bad');
ROLLBACK;

\echo '=== A7. after rollback: gap list is back to 144, nothing left behind'
SELECT count(*) AS products_in_reconciliation FROM stock_reconciliation;
SELECT count(*) AS log_rows_above_old_max FROM inventory_log WHERE log_id > 982487 AND note LIKE '%test%';

\echo '=== A8. speed: an auditor walks one product (68-row trail) and the whole-trail count'
SELECT count(*) FROM stock_trail WHERE product_id = 7667;
