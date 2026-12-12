-- =============================================================================
-- Day 7 Query Library: Aggregation, Filtering & OLAP Grouping (Q26 - Q40)
-- =============================================================================

-- Q26 | Difficulty: Easy | Topic: Basic Aggregates (Business Q10)
-- Business question: What is the order count, total revenue, and average order value (AOV) per dark store?
SELECT
  w.warehouse_code,
  w.name AS store_name,
  w.city,
  COUNT(*)                                            AS total_orders,
  COUNT(*) FILTER (WHERE o.status = 'DELIVERED')      AS delivered_orders,
  SUM(o.total_amount) FILTER (WHERE o.status <> 'CANCELLED') AS gross_revenue,
  ROUND(AVG(o.total_amount) FILTER (WHERE o.status <> 'CANCELLED'), 2) AS avg_order_value,
  MIN(o.total_amount) FILTER (WHERE o.status <> 'CANCELLED') AS min_order_value,
  MAX(o.total_amount) FILTER (WHERE o.status <> 'CANCELLED') AS max_order_value
FROM core.orders o
INNER JOIN core.warehouses w ON w.warehouse_id = o.warehouse_id
GROUP BY w.warehouse_code, w.name, w.city
ORDER BY gross_revenue DESC;

-- Q27 | Difficulty: Easy | Topic: COUNT(DISTINCT) Customer Reach
-- Business question: How many unique active customers and SKUs did each dark store serve in 2026?
SELECT
  w.warehouse_code,
  w.city,
  COUNT(DISTINCT o.customer_id) AS unique_customers,
  COUNT(DISTINCT oi.product_id) AS unique_skus_sold,
  SUM(oi.quantity)              AS total_units_sold
FROM core.orders o
INNER JOIN core.warehouses w  ON w.warehouse_id = o.warehouse_id
INNER JOIN core.order_items oi ON oi.order_id   = o.order_id
WHERE o.status <> 'CANCELLED'
GROUP BY w.warehouse_code, w.city
ORDER BY unique_customers DESC;

-- Q28 | Difficulty: Medium | Topic: Aggregate Loss Reporting (Business Q15)
-- Business question: How much stock quantity and cost value was lost to wastage per root category?
WITH RECURSIVE cat_tree AS (
  SELECT category_id, category_id AS root_id, name AS root_name
  FROM core.categories
  WHERE parent_category_id IS NULL
  UNION ALL
  SELECT c.category_id, ct.root_id, ct.root_name
  FROM core.categories c
  INNER JOIN cat_tree ct ON ct.category_id = c.parent_category_id
)
SELECT
  ct.root_name AS root_category,
  COUNT(*)     AS wastage_events,
  SUM(wr.quantity) AS units_wasted,
  SUM(wr.quantity * wr.unit_cost_loss) AS total_wastage_value
FROM core.wastage_records wr
INNER JOIN core.products p ON p.product_id = wr.product_id
INNER JOIN cat_tree ct     ON ct.category_id = p.category_id
GROUP BY ct.root_name
ORDER BY total_wastage_value DESC;

-- Q29 | Difficulty: Medium | Topic: Supplier Delivery Lag (Business Q12)
-- Business question: Which suppliers deliver late relative to expected_delivery_date, and by how many days on average?
SELECT
  s.supplier_code,
  s.name AS supplier_name,
  COUNT(*) AS total_grns,
  COUNT(*) FILTER (WHERE g.received_at::date > po.expected_delivery_date) AS late_deliveries,
  ROUND(AVG(GREATEST(0, g.received_at::date - po.expected_delivery_date)), 2) AS avg_delay_days
FROM core.grns g
INNER JOIN core.purchase_orders po ON po.po_id     = g.po_id
INNER JOIN core.suppliers s        ON s.supplier_id = po.supplier_id
GROUP BY s.supplier_code, s.name
HAVING COUNT(*) FILTER (WHERE g.received_at::date > po.expected_delivery_date) > 0
ORDER BY avg_delay_days DESC, late_deliveries DESC
LIMIT 25;

-- Q30 | Difficulty: Medium | Topic: GROUP BY with HAVING (Dock Rejection > 5%)
-- Business question: Which suppliers have more than 5% of received units rejected at dock inspection?
SELECT
  s.supplier_code,
  s.name AS supplier_name,
  SUM(gi.received_qty) AS accepted_units,
  SUM(gi.rejected_qty) AS rejected_units,
  ROUND(
    100.0 * SUM(gi.rejected_qty) / NULLIF(SUM(gi.received_qty + gi.rejected_qty), 0),
    2
  ) AS rejection_pct
FROM core.grn_items gi
INNER JOIN core.grns g             ON g.grn_id      = gi.grn_id
INNER JOIN core.purchase_orders po ON po.po_id      = g.po_id
INNER JOIN core.suppliers s        ON s.supplier_id = po.supplier_id
GROUP BY s.supplier_code, s.name
HAVING SUM(gi.rejected_qty)::numeric / NULLIF(SUM(gi.received_qty + gi.rejected_qty), 0) > 0.05
ORDER BY rejection_pct DESC;

-- Q31 | Difficulty: Medium | Topic: GROUP BY with HAVING (Business Q13 Fill Rate)
-- Business question: What is the supplier fill rate (received / ordered) for suppliers with at least 10 POs?
SELECT
  s.supplier_code,
  s.name AS supplier_name,
  COUNT(DISTINCT po.po_id) AS po_count,
  SUM(pi.ordered_qty)      AS total_ordered,
  SUM(pi.received_qty)     AS total_received,
  ROUND(100.0 * SUM(pi.received_qty) / NULLIF(SUM(pi.ordered_qty), 0), 2) AS fill_rate_pct
FROM core.purchase_orders po
INNER JOIN core.purchase_order_items pi ON pi.po_id      = po.po_id
INNER JOIN core.suppliers s             ON s.supplier_id = po.supplier_id
GROUP BY s.supplier_code, s.name
HAVING COUNT(DISTINCT po.po_id) >= 10
ORDER BY fill_rate_pct ASC, total_ordered DESC
LIMIT 30;

-- Q32 | Difficulty: Medium | Topic: GROUP BY with HAVING (High-Return Products, Business Q16)
-- Business question: Which products have the highest return rate among products with at least 100 units sold?
WITH sold AS (
  SELECT oi.product_id, SUM(oi.quantity) AS qty_sold
  FROM core.order_items oi
  GROUP BY oi.product_id
  HAVING SUM(oi.quantity) >= 100
),
ret AS (
  SELECT oi.product_id, SUM(ri.quantity) AS qty_returned
  FROM core.return_items ri
  INNER JOIN core.order_items oi ON oi.order_item_id = ri.order_item_id
  GROUP BY oi.product_id
)
SELECT
  p.sku,
  p.name AS product_name,
  s.qty_sold,
  COALESCE(r.qty_returned, 0) AS qty_returned,
  ROUND(100.0 * COALESCE(r.qty_returned, 0) / s.qty_sold, 2) AS return_rate_pct
FROM sold s
INNER JOIN core.products p ON p.product_id = s.product_id
LEFT JOIN ret r            ON r.product_id = s.product_id
ORDER BY return_rate_pct DESC, qty_returned DESC
LIMIT 25;

-- Q33 | Difficulty: Medium | Topic: Conditional Aggregation with FILTER (Order Status Pivot)
-- Business question: Show order counts broken down by status columns for every dark store with > 1,000 orders.
SELECT
  w.warehouse_code,
  w.name AS store,
  COUNT(*)                                              AS total_orders,
  COUNT(*) FILTER (WHERE o.status = 'DELIVERED')        AS delivered,
  COUNT(*) FILTER (WHERE o.status = 'PLACED')           AS placed,
  COUNT(*) FILTER (WHERE o.status = 'PACKED')           AS packed,
  COUNT(*) FILTER (WHERE o.status = 'OUT_FOR_DELIVERY') AS out_for_delivery,
  COUNT(*) FILTER (WHERE o.status = 'CANCELLED')        AS cancelled,
  ROUND(AVG(o.total_amount), 2)                         AS avg_order_value
FROM core.orders o
INNER JOIN core.warehouses w ON w.warehouse_id = o.warehouse_id
GROUP BY w.warehouse_code, w.name
HAVING COUNT(*) > 1000
ORDER BY total_orders DESC;

-- Q34 | Difficulty: Medium | Topic: Conditional Aggregation with CASE Pivot (Ledger Movement Mix)
-- Business question: Pivot stock_movements unit volume by movement_type for each warehouse.
SELECT
  w.warehouse_code,
  SUM(CASE WHEN sm.movement_type = 'PURCHASE_RECEIPT' THEN sm.quantity ELSE 0 END) AS receipt_units,
  SUM(CASE WHEN sm.movement_type = 'TRANSFER_IN'      THEN sm.quantity ELSE 0 END) AS transfer_in_units,
  SUM(CASE WHEN sm.movement_type = 'TRANSFER_OUT'     THEN sm.quantity ELSE 0 END) AS transfer_out_units,
  SUM(CASE WHEN sm.movement_type = 'SALE'             THEN sm.quantity ELSE 0 END) AS sale_units,
  SUM(CASE WHEN sm.movement_type = 'RETURN'           THEN sm.quantity ELSE 0 END) AS return_units,
  SUM(CASE WHEN sm.movement_type = 'WASTAGE'          THEN sm.quantity ELSE 0 END) AS wastage_units,
  SUM(CASE WHEN sm.movement_type = 'ADJUSTMENT'       THEN sm.quantity ELSE 0 END) AS adjustment_units,
  SUM(sm.quantity) AS net_ending_units
FROM core.stock_movements sm
INNER JOIN core.warehouses w ON w.warehouse_id = sm.warehouse_id
GROUP BY w.warehouse_code
ORDER BY w.warehouse_code;

-- Q35 | Difficulty: Medium | Topic: FILTER Pivot by Payment Method
-- Business question: How does payment method revenue split across cities?
SELECT
  w.city,
  COUNT(*) AS total_payments,
  SUM(p.amount) FILTER (WHERE p.payment_method = 'UPI')    AS upi_revenue,
  SUM(p.amount) FILTER (WHERE p.payment_method = 'CARD')   AS card_revenue,
  SUM(p.amount) FILTER (WHERE p.payment_method = 'COD')    AS cod_revenue,
  SUM(p.amount) FILTER (WHERE p.payment_method = 'WALLET') AS wallet_revenue
FROM core.payments p
INNER JOIN core.orders o     ON o.order_id     = p.order_id
INNER JOIN core.warehouses w ON w.warehouse_id = o.warehouse_id
WHERE p.payment_status <> 'FAILED'
GROUP BY w.city
ORDER BY upi_revenue DESC;

-- Q36 | Difficulty: Easy | Topic: date_trunc Daily Time Series (Business Q7)
-- Business question: What is the daily order count and revenue trend for December 2026?
SELECT
  date_trunc('day', o.placed_at)::date AS order_day,
  COUNT(*)                             AS orders,
  SUM(o.total_amount)                  AS daily_revenue,
  ROUND(AVG(o.total_amount), 2)        AS avg_order_value
FROM core.orders o
WHERE o.status <> 'CANCELLED'
  AND o.placed_at >= TIMESTAMPTZ '2026-12-01 00:00:00+00'
  AND o.placed_at <  TIMESTAMPTZ '2027-01-01 00:00:00+00'
GROUP BY date_trunc('day', o.placed_at)::date
ORDER BY order_day;

-- Q37 | Difficulty: Medium | Topic: date_trunc Monthly Sales Trend (Business Q7)
-- Business question: What is the monthly sales trend across all 12 months of 2026?
SELECT
  date_trunc('month', o.placed_at)::date AS sales_month,
  COUNT(*)                               AS orders,
  COUNT(DISTINCT o.customer_id)          AS active_customers,
  SUM(o.total_amount)                    AS monthly_revenue,
  ROUND(AVG(o.total_amount), 2)          AS avg_order_value
FROM core.orders o
WHERE o.status <> 'CANCELLED'
GROUP BY date_trunc('month', o.placed_at)::date
ORDER BY sales_month;

-- Q38 | Difficulty: Hard | Topic: ROLLUP (Hierarchical Category Revenue)
-- Business question: Show revenue rolled up from leaf category to parent category to grand total.
SELECT
  COALESCE(root_c.name, 'ALL ROOT CATEGORIES') AS root_category,
  COALESCE(mid_c.name,  'ALL SUBCATEGORIES')   AS subcategory,
  SUM(oi.quantity * oi.unit_price)             AS revenue,
  SUM(oi.quantity)                             AS units_sold
FROM core.order_items oi
INNER JOIN core.orders o         ON o.order_id     = oi.order_id
INNER JOIN core.products p       ON p.product_id   = oi.product_id
INNER JOIN core.categories leaf  ON leaf.category_id = p.category_id
INNER JOIN core.categories mid_c ON mid_c.category_id = leaf.parent_category_id
INNER JOIN core.categories root_c ON root_c.category_id = mid_c.parent_category_id
WHERE o.status <> 'CANCELLED'
GROUP BY ROLLUP (root_c.name, mid_c.name)
ORDER BY root_c.name NULLS LAST, mid_c.name NULLS LAST;

-- Q39 | Difficulty: Hard | Topic: CUBE (Multi-dimensional Sales Summary)
-- Business question: Analyze revenue across every combination of city, root category, and quarter in 2026.
SELECT
  COALESCE(w.city, 'ALL CITIES')        AS city,
  COALESCE(root_c.name, 'ALL CATEGORIES') AS root_category,
  COALESCE('Q' || EXTRACT(QUARTER FROM o.placed_at)::int::text, 'ALL QUARTERS') AS quarter,
  SUM(oi.quantity * oi.unit_price)      AS revenue
FROM core.order_items oi
INNER JOIN core.orders o          ON o.order_id     = oi.order_id
INNER JOIN core.warehouses w      ON w.warehouse_id = o.warehouse_id
INNER JOIN core.products p        ON p.product_id   = oi.product_id
INNER JOIN core.categories leaf   ON leaf.category_id = p.category_id
INNER JOIN core.categories mid_c  ON mid_c.category_id = leaf.parent_category_id
INNER JOIN core.categories root_c ON root_c.category_id = mid_c.parent_category_id
WHERE o.status <> 'CANCELLED'
GROUP BY CUBE (w.city, root_c.name, EXTRACT(QUARTER FROM o.placed_at)::int)
ORDER BY city, root_category, quarter
LIMIT 100;

-- Q40 | Difficulty: Hard | Topic: GROUPING SETS + GROUPING() bitmask
-- Business question: Produce city-level, monthly-level, and grand-total revenue summaries in a single scan.
SELECT
  GROUPING(w.city)                                         AS is_all_cities,
  GROUPING(date_trunc('month', o.placed_at)::date)         AS is_all_months,
  COALESCE(w.city, 'ALL CITIES')                           AS city,
  COALESCE(to_char(date_trunc('month', o.placed_at)::date, 'YYYY-MM'), 'ALL MONTHS') AS month,
  COUNT(*)                                                 AS order_count,
  SUM(o.total_amount)                                      AS revenue
FROM core.orders o
INNER JOIN core.warehouses w ON w.warehouse_id = o.warehouse_id
WHERE o.status <> 'CANCELLED'
GROUP BY GROUPING SETS (
  (w.city),
  (date_trunc('month', o.placed_at)::date),
  ()
)
ORDER BY is_all_cities, is_all_months, city, month;
