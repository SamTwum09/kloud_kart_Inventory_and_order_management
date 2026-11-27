-- 04_monday_report.sql: Stage 4. Safe to re-run.
\timing on

-- The index that makes single-customer lookups instant (measured in before/after)
CREATE INDEX IF NOT EXISTS orders_customer_date_idx
    ON orders (customer_id, order_date) INCLUDE (total_amount, status_clean);

-- 1. The report window lives in ONE place. Change the date, refresh, done.
CREATE TABLE IF NOT EXISTS report_settings (
    id int PRIMARY KEY CHECK (id = 1),
    as_of_date date NOT NULL);
INSERT INTO report_settings VALUES (1, DATE '2026-08-31') ON CONFLICT (id) DO NOTHING;

CREATE OR REPLACE VIEW report_window AS
SELECT as_of_date,
       (date_trunc('month', as_of_date) - interval '11 months')::date AS window_start,
       (as_of_date + 1) AS window_end_exclusive
FROM report_settings;

DROP VIEW IF EXISTS top_100_customers_with_contact;
DROP VIEW IF EXISTS top_100_customers;
DROP MATERIALIZED VIEW IF EXISTS mv_customer_monthly;
DROP MATERIALIZED VIEW IF EXISTS mv_customer_spend;

-- 2. One row per customer: total, count, 12-month spend, rank, duplicate flag.
CREATE MATERIALIZED VIEW mv_customer_spend AS
WITH w AS (SELECT * FROM report_window),
agg AS (
    SELECT o.customer_id,
           sum(o.total_amount) AS total_spent,
           count(*)            AS order_count,
           coalesce(sum(o.total_amount) FILTER (WHERE o.order_date >= w.window_start), 0) AS spend_12m
    FROM orders o
    JOIN customers c ON c.customer_id = o.customer_id
    CROSS JOIN w
    WHERE o.status_clean IN ('completed', 'shipped')
      AND o.order_date < w.window_end_exclusive
    GROUP BY o.customer_id),
emails AS (
    SELECT customer_id, lower(btrim(email)) AS email_norm,
           -- NULL or blank emails all fall in one partition; they are not a shared address
           coalesce(lower(btrim(email)), '') <> ''
             AND count(*) OVER (PARTITION BY lower(btrim(email))) > 1 AS shares_email
    FROM customers)
SELECT a.customer_id, c.full_name, e.email_norm AS email, e.shares_email,
       a.total_spent, a.order_count, a.spend_12m,
       rank() OVER (ORDER BY a.total_spent DESC) AS spend_rank
FROM agg a
JOIN customers c ON c.customer_id = a.customer_id
JOIN emails e    ON e.customer_id = a.customer_id;

CREATE UNIQUE INDEX mv_customer_spend_pk   ON mv_customer_spend (customer_id);
CREATE INDEX        mv_customer_spend_rank ON mv_customer_spend (spend_rank);

-- 3. Monthly spend for the trailing 12 months, with a running total per customer.
CREATE MATERIALIZED VIEW mv_customer_monthly AS
WITH w AS (SELECT * FROM report_window),
months AS (
    SELECT generate_series(w.window_start::timestamp,
                           (w.window_start + interval '11 months')::timestamp,
                           interval '1 month')::date AS month_start
    FROM w),
spend AS (
    SELECT o.customer_id, date_trunc('month', o.order_date)::date AS month_start,
           sum(o.total_amount) AS spend
    FROM orders o CROSS JOIN w
    WHERE o.status_clean IN ('completed', 'shipped')
      AND o.order_date >= w.window_start AND o.order_date < w.window_end_exclusive
    GROUP BY 1, 2)
SELECT s.customer_id, m.month_start,
       coalesce(sp.spend, 0) AS spend,
       sum(coalesce(sp.spend, 0)) OVER (
           PARTITION BY s.customer_id ORDER BY m.month_start
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS running_total
FROM mv_customer_spend s
CROSS JOIN months m
LEFT JOIN spend sp ON sp.customer_id = s.customer_id AND sp.month_start = m.month_start;

CREATE UNIQUE INDEX mv_customer_monthly_pk ON mv_customer_monthly (customer_id, month_start);

-- 4. The Monday view: top 100, with a flag for shared emails. Masked by default, so the view that
--    is safe to share is the one people reach for first: initials instead of the name, and only
--    the first letter and the domain of the email (e.g. 'N. D.' and 'n***@gmail.com').
CREATE VIEW top_100_customers AS
SELECT spend_rank, customer_id,
       regexp_replace(btrim(full_name), '(\S)\S*', '\1.', 'g')       AS name_initials,
       left(email, 1) || '***' || substring(email FROM '@.*')        AS email_masked,
       shares_email, total_spent, order_count, spend_12m
FROM mv_customer_spend
WHERE spend_rank <= 100
ORDER BY spend_rank, customer_id;

--    The same list with full names and emails, for when Adwoa needs to contact a customer.
CREATE VIEW top_100_customers_with_contact AS
SELECT spend_rank, customer_id, full_name, email, shares_email,
       total_spent, order_count, spend_12m
FROM mv_customer_spend
WHERE spend_rank <= 100
ORDER BY spend_rank, customer_id;

ANALYZE mv_customer_spend;
ANALYZE mv_customer_monthly;

-- 5. One call refreshes both stored reports, in the order they depend on each
--    other, without blocking readers. Schedule it before Monday's reading
--    (see README, "Keeping the report fresh").
CREATE OR REPLACE FUNCTION refresh_reports()
RETURNS TABLE (report text, refreshed_at timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
BEGIN
    REFRESH MATERIALIZED VIEW CONCURRENTLY mv_customer_spend;
    REFRESH MATERIALIZED VIEW CONCURRENTLY mv_customer_monthly;
    RETURN QUERY VALUES ('mv_customer_spend'::text, clock_timestamp()),
                        ('mv_customer_monthly'::text, clock_timestamp());
END
$$;

-- ========== CHECKS ==========
\echo '=== C1. totals must equal the waterfall: 38581 / 124025 / 380090162.62 / 375206256.16'
SELECT count(*) AS customers, sum(order_count) AS orders,
       round(sum(total_spent), 2) AS spent, round(sum(spend_12m), 2) AS spent_12m
FROM mv_customer_spend;

\echo '=== C2. monthly table: rows (expect 38581 x 12 = 462972), sum of monthly spend (expect 375206256.16)'
SELECT count(*) AS rows, round(sum(spend), 2) AS monthly_spend_sum FROM mv_customer_monthly;

\echo '=== C3. running total ends at each customers 12-month spend (expect 0 mismatches)'
SELECT count(*) AS mismatches
FROM mv_customer_monthly m JOIN mv_customer_spend s USING (customer_id)
WHERE m.month_start = (SELECT date_trunc('month', as_of_date)::date FROM report_settings)
    AND abs(m.running_total - s.spend_12m) > 0.005;

\echo '=== C4. ranking functions compared: rows returned for "top 100"'
SELECT count(*) FILTER (WHERE r  <= 100) AS rank_fn,
       count(*) FILTER (WHERE dr <= 100) AS dense_rank_fn,
       count(*) FILTER (WHERE rn <= 100) AS row_number_fn
FROM (SELECT rank()       OVER (ORDER BY total_spent DESC) AS r,
             dense_rank() OVER (ORDER BY total_spent DESC) AS dr,
             row_number() OVER (ORDER BY total_spent DESC) AS rn
      FROM mv_customer_spend) t;

\echo '=== C5. top 10 customers'
SELECT * FROM top_100_customers LIMIT 10;

\echo '=== C6. duplicates inside the top 100 (flagged, not merged)'
SELECT count(*) AS top100_rows_sharing_an_email FROM top_100_customers WHERE shares_email;

\echo '=== C7. one customers 12 months with running total (busiest customer)'
SELECT month_start, spend, running_total FROM mv_customer_monthly
WHERE customer_id = 134846 ORDER BY month_start;

-- ========== TIMINGS (what Adwoa will feel) ==========
\echo '=== T1. read the top 100'
SELECT count(*) FROM top_100_customers;
\echo '=== T2. read one customers year'
SELECT count(*) FROM mv_customer_monthly WHERE customer_id = 134846;
\echo '=== T3. refresh both without blocking readers'
SELECT * FROM refresh_reports();
