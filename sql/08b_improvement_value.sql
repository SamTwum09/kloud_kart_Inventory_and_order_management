-- 08b_improvement_value.sql: rank the restock list by sales value per day. Safe to re-run.
CREATE OR REPLACE VIEW restock_priority_by_value AS
SELECT pc.product_id, pc.product_name, pc.stock_quantity,
       pc.units_sold_window AS sold_30d, pc.days_cover, pc.cover_status,
       pc.suggested_reorder_qty, p.price,
       round(pc.daily_rate * p.price, 2) AS daily_sales_value
FROM product_cover pc
JOIN products p ON p.product_id = pc.product_id
WHERE pc.cover_status IN ('sold out', 'urgent', 'low')
ORDER BY CASE pc.cover_status WHEN 'sold out' THEN 0 WHEN 'urgent' THEN 1 ELSE 2 END,
         daily_sales_value DESC;

\echo '=== V1. top 10 sold-out products by sales value per day'
SELECT product_id, product_name, sold_30d, price, daily_sales_value, suggested_reorder_qty
FROM restock_priority_by_value WHERE cover_status = 'sold out' LIMIT 10;

\echo '=== V2. sales value per day sitting in sold-out products (if demand holds)'
SELECT count(*) AS sold_out_products, round(sum(daily_sales_value)) AS sales_value_per_day
FROM restock_priority_by_value WHERE cover_status = 'sold out';

\echo '=== V3. share of that value in the top 50 sold-out products'
SELECT round(100.0 * sum(daily_sales_value) FILTER (WHERE rn <= 50) / sum(daily_sales_value), 1) AS pct_in_top_50
FROM (SELECT daily_sales_value, row_number() OVER (ORDER BY daily_sales_value DESC) AS rn
      FROM restock_priority_by_value WHERE cover_status = 'sold out') t;
