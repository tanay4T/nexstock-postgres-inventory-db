-- =============================================================================
-- Day 10 Query Library: Window Functions (Q49 - Q60)
-- =============================================================================

-- Q49 | Difficulty: Medium | Topic: Running Balance with ROWS + Unique Tiebreaker (Business Q4)
-- Business question: Compute the chronological running stock balance for product 42 in warehouse 2.
SELECT
  sm.movement_id,
  sm.moved_at,
  sm.movement_type,
  sm.batch_id,
  sm.quantity,
  SUM(sm.quantity) OVER (
    PARTITION BY sm.warehouse_id, sm.product_id
    ORDER BY sm.moved_at, sm.movement_id
    ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
  ) AS running_balance
FROM core.stock_movements sm
WHERE sm.warehouse_id = 2
  AND sm.product_id   = 42
ORDER BY sm.moved_at, sm.movement_id;

-- Q50 | Difficulty: Medium | Topic: Window Running-Balance Verification
-- Business question: Verify that the final running balance row matches core.stock_levels for sampled (store, product) pairs.
WITH running AS (
  SELECT
    sm.warehouse_id,
    sm.product_id,
    SUM(sm.quantity) OVER (
      PARTITION BY sm.warehouse_id, sm.product_id
      ORDER BY sm.moved_at, sm.movement_id
      ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) AS running_balance,
    ROW_NUMBER() OVER (
      PARTITION BY sm.warehouse_id, sm.product_id
      ORDER BY sm.moved_at DESC, sm.movement_id DESC
    ) AS rev_rn
  FROM core.stock_movements sm
  WHERE sm.warehouse_id = 2
    AND sm.product_id BETWEEN 1 AND 25
),
levels AS (
  SELECT warehouse_id, product_id, SUM(quantity) AS level_qty
  FROM core.stock_levels
  WHERE warehouse_id = 2
    AND product_id BETWEEN 1 AND 25
  GROUP BY warehouse_id, product_id
)
SELECT
  r.warehouse_id,
  r.product_id,
  r.running_balance AS final_ledger_balance,
  COALESCE(l.level_qty, 0) AS stock_levels_sum,
  (r.running_balance = COALESCE(l.level_qty, 0)) AS is_reconciled
FROM running r
LEFT JOIN levels l
  ON l.warehouse_id = r.warehouse_id
 AND l.product_id   = r.product_id
WHERE r.rev_rn = 1
ORDER BY r.product_id;

-- Q51 | Difficulty: Medium | Topic: ROW_NUMBER Top-N per Partition (Business Q6)
-- Business question: What are the top 10 products by revenue per dark store per month?
WITH monthly_sku AS (
  SELECT
    o.warehouse_id,
    date_trunc('month', o.placed_at)::date AS sales_month,
    oi.product_id,
    SUM(oi.quantity * oi.unit_price)       AS revenue,
    SUM(oi.quantity)                       AS units_sold
  FROM core.orders o
  INNER JOIN core.order_items oi ON oi.order_id = o.order_id
  WHERE o.status <> 'CANCELLED'
  GROUP BY o.warehouse_id, date_trunc('month', o.placed_at)::date, oi.product_id
),
ranked AS (
  SELECT
    warehouse_id,
    sales_month,
    product_id,
    revenue,
    units_sold,
    ROW_NUMBER() OVER (
      PARTITION BY warehouse_id, sales_month
      ORDER BY revenue DESC, product_id
    ) AS monthly_rank
  FROM monthly_sku
)
SELECT
  w.warehouse_code,
  r.sales_month,
  r.monthly_rank,
  p.sku,
  p.name AS product_name,
  r.units_sold,
  r.revenue
FROM ranked r
INNER JOIN core.warehouses w ON w.warehouse_id = r.warehouse_id
INNER JOIN core.products p   ON p.product_id   = r.product_id
WHERE r.monthly_rank <= 10
  AND r.sales_month = DATE '2026-11-01'
ORDER BY w.warehouse_code, r.monthly_rank
LIMIT 60;

-- Q52 | Difficulty: Easy | Topic: ROW_NUMBER vs RANK vs DENSE_RANK
-- Business question: Contrast ROW_NUMBER, RANK, and DENSE_RANK on SKU unit sales where ties occur.
WITH sku_units AS (
  SELECT
    p.product_id,
    p.sku,
    p.name,
    COALESCE(SUM(oi.quantity), 0) AS total_units
  FROM core.products p
  LEFT JOIN core.order_items oi ON oi.product_id = p.product_id
  GROUP BY p.product_id, p.sku, p.name
)
SELECT
  sku,
  name,
  total_units,
  ROW_NUMBER() OVER (ORDER BY total_units DESC, product_id) AS row_num,
  RANK()       OVER (ORDER BY total_units DESC)             AS rnk,
  DENSE_RANK() OVER (ORDER BY total_units DESC)             AS dense_rnk
FROM sku_units
ORDER BY total_units DESC, product_id
LIMIT 30;

-- Q53 | Difficulty: Medium | Topic: LAG Month-over-Month Growth (Business Q7)
-- Business question: Compute monthly sales revenue and month-over-month growth percentage in 2026.
WITH monthly AS (
  SELECT
    date_trunc('month', o.placed_at)::date AS sales_month,
    COUNT(*)                               AS orders,
    SUM(o.total_amount)                    AS revenue
  FROM core.orders o
  WHERE o.status <> 'CANCELLED'
  GROUP BY date_trunc('month', o.placed_at)::date
)
SELECT
  sales_month,
  orders,
  revenue,
  LAG(revenue) OVER (ORDER BY sales_month) AS prev_month_revenue,
  ROUND(
    100.0 * (revenue - LAG(revenue) OVER (ORDER BY sales_month))
    / NULLIF(LAG(revenue) OVER (ORDER BY sales_month), 0),
    2
  ) AS mom_growth_pct
FROM monthly
ORDER BY sales_month;

-- Q54 | Difficulty: Medium | Topic: LAG / LEAD Inter-Order Interval
-- Business question: Measure the days elapsed until each customer's next order for repeat buyers.
WITH cust_orders AS (
  SELECT
    customer_id,
    order_id,
    placed_at,
    LEAD(placed_at) OVER (PARTITION BY customer_id ORDER BY placed_at, order_id) AS next_order_at
  FROM core.orders
  WHERE customer_id BETWEEN 7501 AND 7540
    AND status <> 'CANCELLED'
)
SELECT
  customer_id,
  order_id,
  placed_at,
  next_order_at,
  ROUND(EXTRACT(EPOCH FROM (next_order_at - placed_at)) / 86400.0, 2) AS days_to_next_order
FROM cust_orders
WHERE next_order_at IS NOT NULL
ORDER BY customer_id, placed_at
LIMIT 40;

-- Q55 | Difficulty: Hard | Topic: Calendar-Based Moving Average (RANGE with INTERVAL)
-- Business question: Compute the 7-day calendar rolling average units sold per top product.
WITH daily AS (
  SELECT
    sm.product_id,
    sm.moved_at::date AS sale_day,
    -SUM(sm.quantity) AS units_sold
  FROM core.stock_movements sm
  WHERE sm.movement_type = 'SALE'
    AND sm.product_id <= 10
  GROUP BY sm.product_id, sm.moved_at::date
)
SELECT
  product_id,
  sale_day,
  units_sold,
  ROUND(
    AVG(units_sold) OVER (
      PARTITION BY product_id
      ORDER BY sale_day
      RANGE BETWEEN INTERVAL '6 days' PRECEDING AND CURRENT ROW
    ),
    2
  ) AS avg_7d_units
FROM daily
ORDER BY product_id, sale_day DESC
LIMIT 50;

-- Q56 | Difficulty: Medium | Topic: Row-Based Rolling Average (3-Order Window)
-- Business question: Track each customer's 3-order rolling average basket value.
SELECT
  o.customer_id,
  o.order_number,
  o.placed_at,
  o.total_amount,
  ROUND(
    AVG(o.total_amount) OVER (
      PARTITION BY o.customer_id
      ORDER BY o.placed_at, o.order_id
      ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
    ),
    2
  ) AS rolling_3_order_avg
FROM core.orders o
WHERE o.status <> 'CANCELLED'
  AND o.customer_id BETWEEN 7501 AND 7520
ORDER BY o.customer_id, o.placed_at
LIMIT 50;

-- Q57 | Difficulty: Medium | Topic: NTILE & PERCENT_RANK (Customer Spend Quartiles)
-- Business question: Segment active customers into spend quartiles (1 = top 25% spenders).
WITH cust_spend AS (
  SELECT
    o.customer_id,
    COUNT(*)            AS order_count,
    SUM(o.total_amount) AS lifetime_spend
  FROM core.orders o
  WHERE o.status <> 'CANCELLED'
  GROUP BY o.customer_id
)
SELECT
  cs.customer_id,
  c.full_name,
  cs.order_count,
  cs.lifetime_spend,
  NTILE(4) OVER (ORDER BY cs.lifetime_spend DESC, cs.customer_id) AS spend_quartile,
  ROUND(PERCENT_RANK() OVER (ORDER BY cs.lifetime_spend)::numeric, 4) AS spend_pct_rank
FROM cust_spend cs
INNER JOIN core.customers c ON c.customer_id = cs.customer_id
ORDER BY cs.lifetime_spend DESC
LIMIT 40;

-- Q58 | Difficulty: Medium | Topic: FIRST_VALUE & LAST_VALUE (Full Partition Frame)
-- Business question: Show each product's initial contract cost and latest contract cost per supplier.
SELECT DISTINCT
  sp.supplier_id,
  s.name AS supplier_name,
  sp.product_id,
  p.sku,
  FIRST_VALUE(sp.contract_cost) OVER w AS first_contract_cost,
  LAST_VALUE(sp.contract_cost)  OVER w AS latest_contract_cost
FROM core.supplier_products sp
INNER JOIN core.suppliers s ON s.supplier_id = sp.supplier_id
INNER JOIN core.products p  ON p.product_id  = sp.product_id
WINDOW w AS (
  PARTITION BY sp.supplier_id, sp.product_id
  ORDER BY sp.valid_from
  ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING
)
ORDER BY sp.product_id, sp.supplier_id
LIMIT 40;

-- Q59 | Difficulty: Hard | Topic: Gaps and Islands (Consecutive-Day Sales Streaks)
-- Business question: Identify the longest consecutive-day sales streaks per dark store and product.
WITH daily_sales AS (
  SELECT DISTINCT
    warehouse_id,
    product_id,
    moved_at::date AS sale_day
  FROM core.stock_movements
  WHERE movement_type = 'SALE'
    AND product_id <= 50
),
grouped AS (
  SELECT
    warehouse_id,
    product_id,
    sale_day,
    sale_day - (DENSE_RANK() OVER (
      PARTITION BY warehouse_id, product_id
      ORDER BY sale_day
    ))::INT AS island_grp
  FROM daily_sales
)
SELECT
  w.warehouse_code,
  p.sku,
  p.name AS product_name,
  MIN(g.sale_day) AS streak_start,
  MAX(g.sale_day) AS streak_end,
  COUNT(*)        AS consecutive_days
FROM grouped g
INNER JOIN core.warehouses w ON w.warehouse_id = g.warehouse_id
INNER JOIN core.products p   ON p.product_id   = g.product_id
GROUP BY w.warehouse_code, p.sku, p.name, g.island_grp
ORDER BY consecutive_days DESC, streak_end DESC
LIMIT 30;

-- Q60 | Difficulty: Medium | Topic: Pareto ABC Revenue Analysis (Business Q11)
-- Business question: Classify SKUs into A (top 80% revenue), B (next 15%), and C (bottom 5%).
WITH rev AS (
  SELECT
    oi.product_id,
    SUM(oi.quantity * oi.unit_price) AS revenue
  FROM core.order_items oi
  INNER JOIN core.orders o ON o.order_id = oi.order_id
  WHERE o.status <> 'CANCELLED'
  GROUP BY oi.product_id
),
ranked AS (
  SELECT
    product_id,
    revenue,
    SUM(revenue) OVER (ORDER BY revenue DESC, product_id) / SUM(revenue) OVER () AS cum_share
  FROM rev
)
SELECT
  p.sku,
  p.name,
  r.revenue,
  ROUND(r.cum_share, 4) AS cum_share,
  CASE
    WHEN r.cum_share <= 0.80 THEN 'A'
    WHEN r.cum_share <= 0.95 THEN 'B'
    ELSE 'C'
  END AS abc_class
FROM ranked r
INNER JOIN core.products p ON p.product_id = r.product_id
ORDER BY r.revenue DESC
LIMIT 50;
