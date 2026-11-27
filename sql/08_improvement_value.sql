-- 08_improvement_value.sql: rank the restock list by sales value per day. Safe to re-run.
--
-- units_sold_window = units sold in the sales window: the report_settings.velocity_days days
-- (30 by default) ending on report_settings.as_of_date (31 Aug 2026). See product_cover.

-- The order in which cover statuses need action: one named mapping instead of numbers in the sort.
CREATE OR REPLACE VIEW cover_status_priority AS
SELECT * FROM (VALUES
    (1, 'sold out', 'no stock left, but it sold in the sales window'),
    (2, 'urgent',   'runs out in fewer than urgent_cover_days'),
    (3, 'low',      'runs out in fewer than low_cover_days')
) AS t(priority, cover_status, meaning);

CREATE OR REPLACE VIEW restock_priority_by_value AS
SELECT pc.product_id, pc.product_name, pc.stock_quantity,
       pc.units_sold_window, pc.days_cover, pc.cover_status,
       pc.suggested_reorder_qty, p.price,
       round(pc.daily_rate * p.price, 2) AS daily_sales_value
FROM product_cover pc
JOIN products p ON p.product_id = pc.product_id
JOIN cover_status_priority csp ON csp.cover_status = pc.cover_status   -- keeps sold out, urgent, low
ORDER BY csp.priority,
         daily_sales_value DESC;

\echo '=== V1. top 10 sold-out products by sales value per day'
SELECT product_id, product_name, units_sold_window, price, daily_sales_value, suggested_reorder_qty
FROM restock_priority_by_value WHERE cover_status = 'sold out' LIMIT 10;

\echo '=== V2. sales value per day sitting in sold-out products (if demand holds)'
SELECT count(*) AS sold_out_products, round(sum(daily_sales_value)) AS sales_value_per_day
FROM restock_priority_by_value WHERE cover_status = 'sold out';

\echo '=== V3. share of that value in the top 50 sold-out products'
SELECT round(100.0 * sum(daily_sales_value) FILTER (WHERE rn <= 50) / sum(daily_sales_value), 1) AS pct_in_top_50
FROM (SELECT daily_sales_value, row_number() OVER (ORDER BY daily_sales_value DESC) AS rn
      FROM restock_priority_by_value WHERE cover_status = 'sold out') t;
