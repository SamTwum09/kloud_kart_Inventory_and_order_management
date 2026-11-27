-- 09_permissions.sql: make the overselling guarantee enforced, not a convention. Safe to re-run.
--
-- The application connects as a member of kloudkart_app. That role can read
-- everything but cannot write to the stock, order or trail tables directly: the
-- only way to change stock is through place_order, restock_product and
-- correct_stock, which run with their owner's rights (SECURITY DEFINER) and a
-- fixed search_path. A manual UPDATE by the application is refused.
--
-- Usage, once per real login:  CREATE ROLE shop_app LOGIN PASSWORD '...' IN ROLE kloudkart_app;
-- The password is chosen at deployment; it is never stored in this repository.

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'kloudkart_app') THEN
        CREATE ROLE kloudkart_app NOLOGIN;
    END IF;
END $$;

GRANT USAGE ON SCHEMA public TO kloudkart_app;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO kloudkart_app;          -- tables, views and stored reports
REVOKE INSERT, UPDATE, DELETE, TRUNCATE
    ON products, orders, order_items, inventory_log FROM kloudkart_app, PUBLIC;

-- Only the application role (and the owner) may call the routines.
REVOKE EXECUTE ON FUNCTION place_order(bigint, bigint, integer)  FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION restock_product(bigint, integer, text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION correct_stock(bigint, integer, text)   FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION refresh_reports()                       FROM PUBLIC;
GRANT  EXECUTE ON FUNCTION place_order(bigint, bigint, integer)  TO kloudkart_app;
GRANT  EXECUTE ON FUNCTION restock_product(bigint, integer, text) TO kloudkart_app;
GRANT  EXECUTE ON FUNCTION correct_stock(bigint, integer, text)   TO kloudkart_app;
GRANT  EXECUTE ON FUNCTION refresh_reports()                       TO kloudkart_app;

-- ========== CHECKS ==========
\echo '=== P1. what the application role may do (expect: read yes, write no, call routines yes)'
SELECT t AS object,
       has_table_privilege('kloudkart_app', t, 'SELECT') AS can_read,
       has_table_privilege('kloudkart_app', t, 'UPDATE') AS can_update,
       has_table_privilege('kloudkart_app', t, 'INSERT') AS can_insert
FROM unnest(ARRAY['products','orders','order_items','inventory_log']) AS t;
SELECT f AS routine, has_function_privilege('kloudkart_app', f, 'EXECUTE') AS can_call
FROM unnest(ARRAY['place_order(bigint,bigint,integer)','restock_product(bigint,integer,text)',
                  'correct_stock(bigint,integer,text)','refresh_reports()']) AS f;

\echo '=== P2. as the application role, an order through place_order works (rolled back)'
BEGIN;
SET LOCAL ROLE kloudkart_app;
SELECT success, message FROM place_order(100001, 5001, 1);
ROLLBACK;
