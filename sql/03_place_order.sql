-- 03_place_order.sql: Stage 3, stop the overselling. Safe to re-run.

-- 1. Numbering. The tables have no auto-numbering today, so the order routine
--    gets its own, starting above the highest id already in use.
CREATE SEQUENCE IF NOT EXISTS orders_order_id_seq AS integer;
CREATE SEQUENCE IF NOT EXISTS order_items_order_item_id_seq AS integer;
CREATE SEQUENCE IF NOT EXISTS inventory_log_log_id_seq AS integer;

SELECT setval('orders_order_id_seq',           (SELECT max(order_id)      FROM orders));
SELECT setval('order_items_order_item_id_seq', (SELECT max(order_item_id) FROM order_items));
SELECT setval('inventory_log_log_id_seq',      (SELECT max(log_id)        FROM inventory_log));

ALTER TABLE orders        ALTER COLUMN order_id      SET DEFAULT nextval('orders_order_id_seq');
ALTER TABLE order_items   ALTER COLUMN order_item_id SET DEFAULT nextval('order_items_order_item_id_seq');
ALTER TABLE inventory_log ALTER COLUMN log_id        SET DEFAULT nextval('inventory_log_log_id_seq');

ALTER SEQUENCE orders_order_id_seq           OWNED BY orders.order_id;
ALTER SEQUENCE order_items_order_item_id_seq OWNED BY order_items.order_item_id;
ALTER SEQUENCE inventory_log_log_id_seq      OWNED BY inventory_log.log_id;

-- 2. Safety net: stock can never be written below zero again.
--    NOT VALID = enforced for every new write, existing bad rows are left for
--    the reconciliation stage (14 products are already negative).
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'products_stock_nonnegative') THEN
        ALTER TABLE products
            ADD CONSTRAINT products_stock_nonnegative CHECK (stock_quantity >= 0) NOT VALID;
    END IF;
END $$;

-- 2b. Stock and price must be present, and price positive. Every existing row
--     passes (01_contract_checks.sql), so these are validated, not NOT VALID.
ALTER TABLE products ALTER COLUMN stock_quantity SET NOT NULL;
ALTER TABLE products ALTER COLUMN price          SET NOT NULL;
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'products_price_positive') THEN
        ALTER TABLE products ADD CONSTRAINT products_price_positive CHECK (price > 0);
    END IF;
END $$;

-- 3. The order-placement routine the application (and race_test.py) calls.
CREATE OR REPLACE FUNCTION place_order(
    p_customer_id bigint,
    p_product_id  bigint,
    p_quantity    integer
) RETURNS TABLE (success boolean, order_id bigint, message text)
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp   -- see 09_permissions.sql
AS $$
#variable_conflict use_column
DECLARE
    v_price    numeric(12,2);
    v_stock    integer;
    v_order_id bigint;
BEGIN
    -- Cheap checks first, before taking any lock.
    IF p_quantity IS NULL OR p_quantity < 1 OR p_quantity > 99 THEN
        RETURN QUERY SELECT false, NULL::bigint, 'Invalid quantity: order between 1 and 99 units'::text;
        RETURN;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM customers WHERE customer_id = p_customer_id) THEN
        RETURN QUERY SELECT false, NULL::bigint, 'Unknown customer'::text;
        RETURN;
    END IF;

    -- The one step that serialises buyers: lock this product's row. A second
    -- buyer waits here until the first commits, then reads the NEW stock level.
    -- Everything below runs while the lock is held, so keep it short.
    SELECT price, stock_quantity INTO v_price, v_stock
    FROM products
    WHERE product_id = p_product_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN QUERY SELECT false, NULL::bigint, 'Unknown product'::text;
        RETURN;
    END IF;

    -- A NULL stock would make the comparison below NULL (not true), so the sale
    -- would go through and stock would stay NULL: unlimited overselling.
    IF v_stock IS NULL THEN
        RETURN QUERY SELECT false, NULL::bigint,
            'Out of stock: stock level unknown, count it with correct_stock first'::text;
        RETURN;
    END IF;

    IF v_stock < p_quantity THEN
        RETURN QUERY SELECT false, NULL::bigint,
            format('Out of stock: %s unit(s) left, %s requested', greatest(v_stock, 0), p_quantity);
        RETURN;
    END IF;

    -- A missing or zero price would fail the order_items price rule and raise an
    -- error to the caller, which the contract forbids. Refuse cleanly instead.
    IF v_price IS NULL OR v_price <= 0 THEN
        RETURN QUERY SELECT false, NULL::bigint, 'Product has no valid price'::text;
        RETURN;
    END IF;

    UPDATE products
    SET stock_quantity = stock_quantity - p_quantity
    WHERE product_id = p_product_id;

    -- New orders start as 'pending': stock is held at checkout, payment is
    -- confirmed later (assumption, see ADR).
    INSERT INTO orders (customer_id, order_date, status, total_amount)
    VALUES (p_customer_id, localtimestamp, 'pending', v_price * p_quantity)
    RETURNING orders.order_id INTO v_order_id;

    INSERT INTO order_items (order_id, product_id, quantity, unit_price)
    VALUES (v_order_id, p_product_id, p_quantity, v_price);

    INSERT INTO inventory_log (product_id, change_qty, reason, created_at, note)
    VALUES (p_product_id, -p_quantity, 'sale', localtimestamp, 'order ' || v_order_id);

    RETURN QUERY SELECT true, v_order_id, 'Order placed'::text;
END
$$;

COMMENT ON FUNCTION place_order(bigint, bigint, integer) IS
 'Places a one-product order. Locks the product row, refuses with "Out of stock" if short, '
 'otherwise decrements stock and writes order, line and stock-log row in ONE transaction. '
 'Guarantee holds only if every stock change goes through this routine.';
