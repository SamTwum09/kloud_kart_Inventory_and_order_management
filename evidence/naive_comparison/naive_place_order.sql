-- naive_place_order.sql: DELIBERATELY NAIVE. For the comparison only. Do not submit as the solution.
CREATE SEQUENCE orders_order_id_seq AS integer;
CREATE SEQUENCE order_items_order_item_id_seq AS integer;
CREATE SEQUENCE inventory_log_log_id_seq AS integer;
SELECT setval('orders_order_id_seq',           (SELECT max(order_id)      FROM orders));
SELECT setval('order_items_order_item_id_seq', (SELECT max(order_item_id) FROM order_items));
SELECT setval('inventory_log_log_id_seq',      (SELECT max(log_id)        FROM inventory_log));
ALTER TABLE orders        ALTER COLUMN order_id      SET DEFAULT nextval('orders_order_id_seq');
ALTER TABLE order_items   ALTER COLUMN order_item_id SET DEFAULT nextval('order_items_order_item_id_seq');
ALTER TABLE inventory_log ALTER COLUMN log_id        SET DEFAULT nextval('inventory_log_log_id_seq');

CREATE OR REPLACE FUNCTION place_order(p_customer_id bigint, p_product_id bigint, p_quantity integer)
RETURNS TABLE (success boolean, order_id bigint, message text)
LANGUAGE plpgsql AS $$
#variable_conflict use_column
DECLARE v_price numeric(12,2); v_stock integer; v_order_id bigint;
BEGIN
    -- read the stock, with NO lock
    SELECT price, stock_quantity INTO v_price, v_stock FROM products WHERE product_id = p_product_id;
    IF NOT FOUND THEN
        RETURN QUERY SELECT false, NULL::bigint, 'Unknown product'::text; RETURN;
    END IF;
    IF v_stock < p_quantity THEN
        RETURN QUERY SELECT false, NULL::bigint, format('Out of stock: %s unit(s) left, %s requested', v_stock, p_quantity); RETURN;
    END IF;
    -- then change it (two buyers can both get here)
    UPDATE products SET stock_quantity = stock_quantity - p_quantity WHERE product_id = p_product_id;
    INSERT INTO orders (customer_id, order_date, status, total_amount)
      VALUES (p_customer_id, localtimestamp, 'pending', v_price * p_quantity) RETURNING orders.order_id INTO v_order_id;
    INSERT INTO order_items (order_id, product_id, quantity, unit_price) VALUES (v_order_id, p_product_id, p_quantity, v_price);
    INSERT INTO inventory_log (product_id, change_qty, reason, created_at, note)
      VALUES (p_product_id, -p_quantity, 'sale', localtimestamp, 'order ' || v_order_id);
    RETURN QUERY SELECT true, v_order_id, 'Order placed'::text;
END $$;
