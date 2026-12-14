-- =============================================================================
-- Day 9 Query Library: CTEs, Recursive CTEs & Bill of Materials (Q41 - Q48)
-- =============================================================================

-- Q41 | Difficulty: Medium | Topic: Chained CTEs (Top Products per Store)
-- Business question: Find the top 3 revenue-generating products for each dark store using step-by-step CTEs.
WITH store_product_sales AS (
  SELECT
    o.warehouse_id,
    oi.product_id,
    SUM(oi.quantity)                 AS units_sold,
    SUM(oi.quantity * oi.unit_price) AS revenue
  FROM core.orders o
  INNER JOIN core.order_items oi ON oi.order_id = o.order_id
  WHERE o.status <> 'CANCELLED'
  GROUP BY o.warehouse_id, oi.product_id
),
ranked_products AS (
  SELECT
    warehouse_id,
    product_id,
    units_sold,
    revenue,
    ROW_NUMBER() OVER (PARTITION BY warehouse_id ORDER BY revenue DESC, product_id) AS rn
  FROM store_product_sales
)
SELECT
  w.warehouse_code,
  w.city,
  rp.rn AS store_rank,
  p.sku,
  p.name AS product_name,
  rp.units_sold,
  rp.revenue
FROM ranked_products rp
INNER JOIN core.warehouses w ON w.warehouse_id = rp.warehouse_id
INNER JOIN core.products p   ON p.product_id   = rp.product_id
WHERE rp.rn <= 3
ORDER BY w.warehouse_code, rp.rn;

-- Q42 | Difficulty: Medium | Topic: Chained CTEs (Store Delivery SLA Scorecard)
-- Business question: Rank dark stores by on-time 15-minute delivery rate and cancellation rate.
WITH store_orders AS (
  SELECT
    warehouse_id,
    COUNT(*) AS total_orders,
    COUNT(*) FILTER (WHERE status = 'DELIVERED') AS delivered_orders,
    COUNT(*) FILTER (WHERE status = 'CANCELLED') AS cancelled_orders,
    COUNT(*) FILTER (
      WHERE status = 'DELIVERED'
        AND delivered_at <= placed_at + INTERVAL '15 minutes'
    ) AS under_15m_orders
  FROM core.orders
  GROUP BY warehouse_id
),
store_metrics AS (
  SELECT
    warehouse_id,
    total_orders,
    delivered_orders,
    ROUND(100.0 * under_15m_orders / NULLIF(delivered_orders, 0), 2) AS sla_15m_pct,
    ROUND(100.0 * cancelled_orders / NULLIF(total_orders, 0), 2)     AS cancel_pct
  FROM store_orders
)
SELECT
  w.warehouse_code,
  w.city,
  sm.total_orders,
  sm.delivered_orders,
  sm.sla_15m_pct,
  sm.cancel_pct
FROM store_metrics sm
INNER JOIN core.warehouses w ON w.warehouse_id = sm.warehouse_id
ORDER BY sm.sla_15m_pct DESC, sm.cancel_pct ASC;

-- Q43 | Difficulty: Medium | Topic: Recursive CTE (Full Category Tree)
-- Business question: Display the full hierarchical category tree with depth and breadcrumb path.
WITH RECURSIVE tree AS (
  SELECT
    category_id,
    parent_category_id,
    name,
    1          AS depth,
    name::text AS path
  FROM core.categories
  WHERE parent_category_id IS NULL
  UNION ALL
  SELECT
    c.category_id,
    c.parent_category_id,
    c.name,
    t.depth + 1,
    t.path || ' > ' || c.name
  FROM core.categories c
  INNER JOIN tree t ON c.parent_category_id = t.category_id
)
SELECT category_id, depth, path
FROM tree
ORDER BY path;

-- Q44 | Difficulty: Medium | Topic: Recursive CTE (Root Ancestor Revenue Rollup)
-- Business question: Map every leaf category to its root ancestor and calculate total revenue per top-level category.
WITH RECURSIVE cat_root AS (
  SELECT
    category_id,
    category_id AS root_id,
    name        AS root_name
  FROM core.categories
  WHERE parent_category_id IS NULL
  UNION ALL
  SELECT
    c.category_id,
    cr.root_id,
    cr.root_name
  FROM core.categories c
  INNER JOIN cat_root cr ON c.parent_category_id = cr.category_id
)
SELECT
  cr.root_name AS top_level_category,
  COUNT(DISTINCT oi.order_id)      AS orders,
  SUM(oi.quantity)                 AS units_sold,
  SUM(oi.quantity * oi.unit_price) AS revenue
FROM core.order_items oi
INNER JOIN core.orders o   ON o.order_id    = oi.order_id
INNER JOIN core.products p ON p.product_id  = oi.product_id
INNER JOIN cat_root cr     ON cr.category_id = p.category_id
WHERE o.status <> 'CANCELLED'
GROUP BY cr.root_name
ORDER BY revenue DESC;

-- Q45 | Difficulty: Medium | Topic: Recursive CTE (Subtree Filter)
-- Business question: List all descendant categories and products under the "Beverages" root category.
WITH RECURSIVE beverages_subtree AS (
  SELECT category_id, name, 1 AS depth
  FROM core.categories
  WHERE name = 'Beverages'
    AND parent_category_id IS NULL
  UNION ALL
  SELECT c.category_id, c.name, bs.depth + 1
  FROM core.categories c
  INNER JOIN beverages_subtree bs ON c.parent_category_id = bs.category_id
)
SELECT
  bs.depth,
  bs.name AS category_name,
  p.sku,
  p.name  AS product_name,
  pp.selling_price
FROM beverages_subtree bs
INNER JOIN core.products p        ON p.category_id = bs.category_id
LEFT JOIN core.product_prices pp  ON pp.product_id = p.product_id AND pp.valid_to IS NULL
ORDER BY bs.depth, bs.name, p.sku
LIMIT 50;

-- Q46 | Difficulty: Hard | Topic: Recursive BOM Explosion (Path Guard + PG14+ CYCLE Clause)
-- Business question: Explode all nested product bundles down to raw component quantities.
-- Version A: Array-path cycle guard
WITH RECURSIVE bom AS (
  SELECT
    pb.bundle_id AS root_id,
    pb.component_id,
    pb.quantity,
    1 AS depth,
    ARRAY[pb.bundle_id, pb.component_id] AS path
  FROM core.product_bundles pb
  UNION ALL
  SELECT
    b.root_id,
    pb.component_id,
    b.quantity * pb.quantity,
    b.depth + 1,
    b.path || pb.component_id
  FROM bom b
  INNER JOIN core.product_bundles pb ON pb.bundle_id = b.component_id
  WHERE pb.component_id <> ALL (b.path)
)
SELECT
  p_root.sku  AS bundle_sku,
  p_root.name AS bundle_name,
  p_comp.sku  AS component_sku,
  p_comp.name AS component_name,
  SUM(b.quantity) AS total_component_qty,
  MAX(b.depth)    AS max_nesting_depth
FROM bom b
INNER JOIN core.products p_root ON p_root.product_id = b.root_id
INNER JOIN core.products p_comp ON p_comp.product_id = b.component_id
WHERE NOT EXISTS (
  SELECT 1 FROM core.product_bundles sub WHERE sub.bundle_id = b.component_id
)
GROUP BY p_root.sku, p_root.name, p_comp.sku, p_comp.name
ORDER BY p_root.sku, total_component_qty DESC;

-- Version B: Built-in PostgreSQL 14+ CYCLE clause on core.product_bundles
WITH RECURSIVE bom_pg14 AS (
  SELECT
    pb.bundle_id AS root_id,
    pb.component_id,
    pb.quantity,
    1 AS depth
  FROM core.product_bundles pb
  UNION ALL
  SELECT
    b.root_id,
    pb.component_id,
    b.quantity * pb.quantity,
    b.depth + 1
  FROM bom_pg14 b
  INNER JOIN core.product_bundles pb ON pb.bundle_id = b.component_id
) CYCLE component_id SET is_cycle USING cycle_path
SELECT
  root_id,
  component_id,
  SUM(quantity) AS total_qty
FROM bom_pg14
WHERE NOT is_cycle
GROUP BY root_id, component_id
ORDER BY root_id, component_id;

-- Q47 | Difficulty: Medium | Topic: Data-Modifying CTE (Update Price + Log in One Statement)
-- Business question: Revise a product's SCD Type 2 price and write an audit log entry in one atomic statement.
BEGIN;
WITH closed AS (
  UPDATE core.product_prices
  SET valid_to   = now(),
      is_current = FALSE
  WHERE product_id = 2
    AND is_current = TRUE
  RETURNING product_id, selling_price AS old_price, mrp, valid_to
),
inserted AS (
  INSERT INTO core.product_prices (product_id, selling_price, mrp, valid_from, valid_to, is_current)
  SELECT product_id, LEAST(mrp, ROUND((old_price * 1.02)::numeric, 2)), mrp, valid_to, NULL, TRUE
  FROM closed
  RETURNING price_id, product_id, selling_price AS new_price, valid_from
)
INSERT INTO audit.change_log (table_name, operation, old_data, new_data)
SELECT
  'core.product_prices',
  'UPDATE',
  jsonb_build_object('product_id', c.product_id, 'selling_price', c.old_price),
  jsonb_build_object('product_id', i.product_id, 'selling_price', i.new_price, 'price_id', i.price_id)
FROM closed c
INNER JOIN inserted i ON i.product_id = c.product_id
RETURNING log_id, table_name, old_data, new_data;
ROLLBACK;

-- Q48 | Difficulty: Medium | Topic: CTE Reused Twice + MATERIALIZED hint
-- Business question: Compare each dark store's total revenue against the company-wide dark-store average.
WITH store_totals AS MATERIALIZED (
  SELECT
    w.warehouse_id,
    w.warehouse_code,
    w.city,
    COUNT(*)            AS order_count,
    SUM(o.total_amount) AS store_revenue
  FROM core.orders o
  INNER JOIN core.warehouses w ON w.warehouse_id = o.warehouse_id
  WHERE o.status <> 'CANCELLED'
    AND w.warehouse_type = 'DARK_STORE'
  GROUP BY w.warehouse_id, w.warehouse_code, w.city
),
company_avg AS (
  SELECT ROUND(AVG(store_revenue), 2) AS avg_store_revenue
  FROM store_totals
)
SELECT
  st.warehouse_code,
  st.city,
  st.order_count,
  st.store_revenue,
  ca.avg_store_revenue,
  ROUND(st.store_revenue - ca.avg_store_revenue, 2) AS variance_vs_avg,
  CASE WHEN st.store_revenue >= ca.avg_store_revenue THEN 'ABOVE_AVG' ELSE 'BELOW_AVG' END AS tier
FROM store_totals st
CROSS JOIN company_avg ca
ORDER BY st.store_revenue DESC;
