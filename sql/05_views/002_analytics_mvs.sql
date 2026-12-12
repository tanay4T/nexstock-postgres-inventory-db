-- 002_analytics_mvs.sql
-- Day 11: Precomputed materialized views with unique indexes for REFRESH CONCURRENTLY.

CREATE MATERIALIZED VIEW IF NOT EXISTS analytics.mv_daily_sales AS
SELECT
  o.warehouse_id,
  o.placed_at::date                AS sales_date,
  COUNT(DISTINCT o.order_id)       AS orders,
  SUM(oi.quantity)                 AS units_sold,
  SUM(oi.quantity * oi.unit_price) AS revenue
FROM core.orders o
INNER JOIN core.order_items oi ON oi.order_id = o.order_id
WHERE o.status = 'DELIVERED'
GROUP BY o.warehouse_id, o.placed_at::date;

CREATE UNIQUE INDEX IF NOT EXISTS uidx_mv_daily_sales_wh_date
  ON analytics.mv_daily_sales (warehouse_id, sales_date);

COMMENT ON MATERIALIZED VIEW analytics.mv_daily_sales IS 'Daily delivered order count, units, and revenue per dark store.';

CREATE MATERIALIZED VIEW IF NOT EXISTS analytics.mv_product_abc AS
WITH rev AS (
  SELECT
    oi.product_id,
    SUM(oi.quantity * oi.unit_price) AS revenue,
    SUM(oi.quantity)                 AS units_sold
  FROM core.order_items oi
  INNER JOIN core.orders o ON o.order_id = oi.order_id
  WHERE o.status <> 'CANCELLED'
  GROUP BY oi.product_id
),
ranked AS (
  SELECT
    product_id,
    revenue,
    units_sold,
    SUM(revenue) OVER (ORDER BY revenue DESC, product_id) / NULLIF(SUM(revenue) OVER (), 0) AS cum_share
  FROM rev
)
SELECT
  p.product_id,
  p.sku,
  p.name AS product_name,
  COALESCE(r.revenue, 0)::numeric(14,2)    AS revenue,
  COALESCE(r.units_sold, 0)::bigint        AS units_sold,
  ROUND(COALESCE(r.cum_share, 1.0), 4)     AS cum_share,
  CASE
    WHEN r.cum_share IS NULL THEN 'C'
    WHEN r.cum_share <= 0.80 THEN 'A'
    WHEN r.cum_share <= 0.95 THEN 'B'
    ELSE 'C'
  END AS abc_class
FROM core.products p
LEFT JOIN ranked r ON r.product_id = p.product_id;

CREATE UNIQUE INDEX IF NOT EXISTS uidx_mv_product_abc_pid
  ON analytics.mv_product_abc (product_id);

COMMENT ON MATERIALIZED VIEW analytics.mv_product_abc IS 'Pareto ABC revenue classification across all 3,000 SKUs (Q11).';
