-- =============================================================================
-- Day 25 Query Library: Star Schema OLAP Queries (Q81 - Q92)
-- =============================================================================

-- Q81 | Difficulty: Medium | Topic: ROLLUP with GROUPING() over Star Schema
-- Business question: Analyze revenue rolled up by year, month, L1 category, and store.
SELECT
  GROUPING(d.month)       AS g_month,
  GROUPING(p.category_l1) AS g_cat,
  GROUPING(w.warehouse_name) AS g_store,
  d.year,
  d.month,
  COALESCE(p.category_l1, 'ALL CATEGORIES') AS category_l1,
  COALESCE(w.warehouse_name, 'ALL STORES')  AS warehouse_name,
  SUM(f.revenue) AS revenue
FROM analytics.fact_sales f
INNER JOIN analytics.dim_date d      USING (date_key)
INNER JOIN analytics.dim_product p   USING (product_key)
INNER JOIN analytics.dim_warehouse w USING (warehouse_key)
GROUP BY ROLLUP (d.year, d.month, p.category_l1, w.warehouse_name)
ORDER BY d.year, d.month NULLS LAST, g_cat, g_store, revenue DESC
LIMIT 80;

-- Q82 | Difficulty: Easy | Topic: Weekend vs Weekday Revenue per Category
-- Business question: Compare weekend vs weekday revenue across L1 categories using dim_date.is_weekend.
SELECT
  p.category_l1,
  SUM(f.revenue) FILTER (WHERE d.is_weekend)     AS weekend_revenue,
  SUM(f.revenue) FILTER (WHERE NOT d.is_weekend) AS weekday_revenue,
  ROUND(100.0 * SUM(f.revenue) FILTER (WHERE d.is_weekend) / NULLIF(SUM(f.revenue), 0), 2) AS weekend_share_pct
FROM analytics.fact_sales f
INNER JOIN analytics.dim_date d    USING (date_key)
INNER JOIN analytics.dim_product p USING (product_key)
GROUP BY p.category_l1
ORDER BY weekend_revenue DESC;

-- Q83 | Difficulty: Medium | Topic: RANK Top 5 Products per Store per Month
-- Business question: Rank the top 5 products by revenue in each store for November 2026.
WITH ranked AS (
  SELECT
    w.warehouse_code,
    d.year,
    d.month,
    p.sku,
    p.name AS product_name,
    SUM(f.revenue) AS revenue,
    RANK() OVER (PARTITION BY w.warehouse_code, d.year, d.month ORDER BY SUM(f.revenue) DESC) AS rnk
  FROM analytics.fact_sales f
  INNER JOIN analytics.dim_date d      USING (date_key)
  INNER JOIN analytics.dim_product p   USING (product_key)
  INNER JOIN analytics.dim_warehouse w USING (warehouse_key)
  WHERE d.year = 2026 AND d.month = 11
  GROUP BY w.warehouse_code, d.year, d.month, p.sku, p.name
)
SELECT warehouse_code, year, month, rnk, sku, product_name, revenue
FROM ranked
WHERE rnk <= 5
ORDER BY warehouse_code, rnk
LIMIT 60;

-- Q84 | Difficulty: Medium | Topic: LAG Month-over-Month Growth per Store
-- Business question: Compute monthly revenue and MoM growth % per dark store from the star schema.
WITH store_month AS (
  SELECT
    w.warehouse_code,
    d.year,
    d.month,
    SUM(f.revenue) AS revenue
  FROM analytics.fact_sales f
  INNER JOIN analytics.dim_date d      USING (date_key)
  INNER JOIN analytics.dim_warehouse w USING (warehouse_key)
  GROUP BY w.warehouse_code, d.year, d.month
)
SELECT
  warehouse_code,
  year,
  month,
  revenue,
  LAG(revenue) OVER (PARTITION BY warehouse_code ORDER BY year, month) AS prev_revenue,
  ROUND(
    100.0 * (revenue - LAG(revenue) OVER (PARTITION BY warehouse_code ORDER BY year, month))
    / NULLIF(LAG(revenue) OVER (PARTITION BY warehouse_code ORDER BY year, month), 0),
    2
  ) AS mom_growth_pct
FROM store_month
ORDER BY warehouse_code, year, month
LIMIT 60;

-- Q85 | Difficulty: Medium | Topic: Year-to-Date Cumulative Revenue
-- Business question: Compute running year-to-date revenue by month across the company.
WITH m_rev AS (
  SELECT d.year, d.month, d.month_name, SUM(f.revenue) AS monthly_revenue
  FROM analytics.fact_sales f
  INNER JOIN analytics.dim_date d USING (date_key)
  GROUP BY d.year, d.month, d.month_name
)
SELECT
  year,
  month,
  month_name,
  monthly_revenue,
  SUM(monthly_revenue) OVER (PARTITION BY year ORDER BY month ROWS UNBOUNDED PRECEDING) AS ytd_revenue
FROM m_rev
ORDER BY year, month;

-- Q86 | Difficulty: Medium | Topic: Festival-Day Uplift vs Normal Days
-- Business question: Compare average daily order revenue on flagged Indian festival dates vs normal days.
WITH daily AS (
  SELECT
    d.full_date,
    d.is_festival,
    SUM(f.revenue) AS day_revenue,
    COUNT(DISTINCT f.order_id) AS day_orders
  FROM analytics.fact_sales f
  INNER JOIN analytics.dim_date d USING (date_key)
  GROUP BY d.full_date, d.is_festival
)
SELECT
  is_festival,
  COUNT(*) AS num_days,
  ROUND(AVG(day_revenue), 2) AS avg_daily_revenue,
  ROUND(AVG(day_orders), 1)  AS avg_daily_orders
FROM daily
GROUP BY is_festival
ORDER BY is_festival DESC;

-- Q87 | Difficulty: Easy | Topic: Gross Margin by Category
-- Business question: Calculate revenue, COGS, gross profit, and gross margin % per L1 category.
SELECT
  p.category_l1,
  SUM(f.revenue)            AS revenue,
  SUM(f.cost)               AS cogs,
  SUM(f.revenue - f.cost)   AS gross_margin,
  ROUND(100.0 * SUM(f.revenue - f.cost) / NULLIF(SUM(f.revenue), 0), 2) AS gross_margin_pct
FROM analytics.fact_sales f
INNER JOIN analytics.dim_product p USING (product_key)
GROUP BY p.category_l1
ORDER BY gross_margin DESC;

-- Q88 | Difficulty: Hard | Topic: Cohort Retention via dim_customer
-- Business question: Measure repeat purchasing across months using dim_customer.first_order_date_key.
SELECT
  dc.first_order_date_key / 100 AS cohort_yyyymm,
  d.year * 100 + d.month        AS order_yyyymm,
  COUNT(DISTINCT f.customer_key) AS active_customers,
  SUM(f.revenue)                 AS cohort_revenue
FROM analytics.fact_sales f
INNER JOIN analytics.dim_customer dc USING (customer_key)
INNER JOIN analytics.dim_date d      USING (date_key)
WHERE dc.first_order_date_key > 0
GROUP BY 1, 2
ORDER BY 1, 2
LIMIT 60;

-- Q89 | Difficulty: Hard | Topic: Stock Cover Days (Snapshot + Sales Fact)
-- Business question: Estimate days of stock cover per dark store (Dec closing stock / avg daily Dec sales).
WITH dec_sales AS (
  SELECT
    f.warehouse_key,
    SUM(f.quantity) / 31.0 AS avg_daily_units
  FROM analytics.fact_sales f
  INNER JOIN analytics.dim_date d USING (date_key)
  WHERE d.year = 2026 AND d.month = 12
  GROUP BY f.warehouse_key
),
dec_closing AS (
  SELECT
    s.warehouse_key,
    SUM(s.closing_qty) AS total_closing_units
  FROM analytics.fact_inventory_snapshot s
  WHERE s.date_key = 20261231
  GROUP BY s.warehouse_key
)
SELECT
  w.warehouse_code,
  w.city,
  dc.total_closing_units,
  ROUND(ds.avg_daily_units, 1) AS avg_daily_units_sold,
  ROUND(dc.total_closing_units / NULLIF(ds.avg_daily_units, 0), 1) AS days_of_cover
FROM dec_closing dc
INNER JOIN analytics.dim_warehouse w USING (warehouse_key)
LEFT JOIN dec_sales ds               USING (warehouse_key)
WHERE w.warehouse_type = 'DARK_STORE'
ORDER BY days_of_cover ASC NULLS LAST;

-- Q90 | Difficulty: Medium | Topic: Supplier On-Time % & Avg Days Late (Accumulating Snapshot)
-- Business question: Evaluate supplier delivery performance from analytics.fact_purchase_order_line.
SELECT
  ds.supplier_code,
  ds.name AS supplier_name,
  COUNT(*) AS po_lines,
  ROUND(100.0 * COUNT(*) FILTER (WHERE f.days_late = 0) / NULLIF(COUNT(*), 0), 2) AS on_time_pct,
  ROUND(AVG(f.days_late), 2) AS avg_days_late,
  ROUND(100.0 * SUM(f.received_qty) / NULLIF(SUM(f.ordered_qty), 0), 2) AS fill_rate_pct
FROM analytics.fact_purchase_order_line f
INNER JOIN analytics.dim_supplier ds USING (supplier_key)
GROUP BY ds.supplier_code, ds.name
ORDER BY on_time_pct ASC, po_lines DESC
LIMIT 25;

-- Q91 | Difficulty: Medium | Topic: Monthly Revenue Pivot per Store (FILTER)
-- Business question: Pivot H2 2026 monthly revenue into columns for each dark store.
SELECT
  w.warehouse_code,
  SUM(f.revenue) FILTER (WHERE d.month = 7)  AS jul_2026,
  SUM(f.revenue) FILTER (WHERE d.month = 8)  AS aug_2026,
  SUM(f.revenue) FILTER (WHERE d.month = 9)  AS sep_2026,
  SUM(f.revenue) FILTER (WHERE d.month = 10) AS oct_2026,
  SUM(f.revenue) FILTER (WHERE d.month = 11) AS nov_2026,
  SUM(f.revenue) FILTER (WHERE d.month = 12) AS dec_2026
FROM analytics.fact_sales f
INNER JOIN analytics.dim_date d      USING (date_key)
INNER JOIN analytics.dim_warehouse w USING (warehouse_key)
GROUP BY w.warehouse_code
ORDER BY w.warehouse_code;

-- Q92 | Difficulty: Medium | Topic: Pareto ABC Categories Making 80% of Revenue
-- Business question: Identify the L1 categories contributing up to 80% of cumulative revenue.
WITH cat_rev AS (
  SELECT
    p.category_l1,
    SUM(f.revenue) AS revenue
  FROM analytics.fact_sales f
  INNER JOIN analytics.dim_product p USING (product_key)
  GROUP BY p.category_l1
),
ranked AS (
  SELECT
    category_l1,
    revenue,
    SUM(revenue) OVER (ORDER BY revenue DESC) / SUM(revenue) OVER () AS cum_share
  FROM cat_rev
)
SELECT
  category_l1,
  revenue,
  ROUND(cum_share, 4) AS cum_share,
  CASE WHEN cum_share <= 0.80 THEN 'A (Top 80%)' ELSE 'B/C' END AS pareto_band
FROM ranked
ORDER BY revenue DESC;
