-- =============================================================================
-- Day 15 Query Library: End-to-End Business Queries (Q61 - Q75)
-- =============================================================================

-- Q61 | Difficulty: Medium | Topic: Late Supplier Deliveries (Business Q12)
-- Business question: Which suppliers delivered late most frequently in 2026?
SELECT
  s.supplier_code,
  s.name AS supplier_name,
  COUNT(*) AS total_deliveries,
  COUNT(*) FILTER (WHERE g.received_at::date > po.expected_delivery_date) AS late_deliveries,
  ROUND(
    100.0 * COUNT(*) FILTER (WHERE g.received_at::date > po.expected_delivery_date) / NULLIF(COUNT(*), 0),
    2
  ) AS late_pct
FROM core.grns g
INNER JOIN core.purchase_orders po ON po.po_id      = g.po_id
INNER JOIN core.suppliers s        ON s.supplier_id = po.supplier_id
GROUP BY s.supplier_code, s.name
HAVING COUNT(*) FILTER (WHERE g.received_at::date > po.expected_delivery_date) > 0
ORDER BY late_pct DESC, late_deliveries DESC
LIMIT 25;

-- Q62 | Difficulty: Medium | Topic: Average Delay Days per Supplier (Business Q12)
-- Business question: By how many days on average does each late supplier miss expected_delivery_date?
SELECT
  s.supplier_code,
  s.name AS supplier_name,
  ROUND(AVG(g.received_at::date - po.expected_delivery_date)
    FILTER (WHERE g.received_at::date > po.expected_delivery_date), 2) AS avg_days_late_when_late,
  MAX(g.received_at::date - po.expected_delivery_date) AS max_days_late
FROM core.grns g
INNER JOIN core.purchase_orders po ON po.po_id      = g.po_id
INNER JOIN core.suppliers s        ON s.supplier_id = po.supplier_id
GROUP BY s.supplier_code, s.name
HAVING COUNT(*) FILTER (WHERE g.received_at::date > po.expected_delivery_date) > 0
ORDER BY avg_days_late_when_late DESC
LIMIT 25;

-- Q63 | Difficulty: Medium | Topic: Supplier Fill Rate (Business Q13)
-- Business question: What is the fill rate (received / ordered) across all suppliers?
SELECT
  s.supplier_code,
  s.name AS supplier_name,
  SUM(pi.ordered_qty)  AS ordered_units,
  SUM(pi.received_qty) AS received_units,
  ROUND(100.0 * SUM(pi.received_qty) / NULLIF(SUM(pi.ordered_qty), 0), 2) AS fill_rate_pct
FROM core.purchase_orders po
INNER JOIN core.purchase_order_items pi ON pi.po_id      = po.po_id
INNER JOIN core.suppliers s             ON s.supplier_id = po.supplier_id
WHERE po.status <> 'CANCELLED'
GROUP BY s.supplier_code, s.name
ORDER BY fill_rate_pct ASC, ordered_units DESC
LIMIT 30;

-- Q64 | Difficulty: Hard | Topic: Supplier Cost Trend with Window Functions (Business Q14)
-- Business question: Track unit cost changes across suppliers and time for products with historical revisions.
SELECT
  p.sku,
  p.name AS product_name,
  s.supplier_code,
  sp.valid_from,
  sp.contract_cost,
  LAG(sp.contract_cost) OVER (
    PARTITION BY sp.product_id, sp.supplier_id
    ORDER BY sp.valid_from
  ) AS previous_cost,
  ROUND(
    100.0 * (sp.contract_cost - LAG(sp.contract_cost) OVER (
      PARTITION BY sp.product_id, sp.supplier_id
      ORDER BY sp.valid_from
    )) / NULLIF(LAG(sp.contract_cost) OVER (
      PARTITION BY sp.product_id, sp.supplier_id
      ORDER BY sp.valid_from
    ), 0),
    2
  ) AS cost_change_pct
FROM core.supplier_products sp
INNER JOIN core.products p  ON p.product_id  = sp.product_id
INNER JOIN core.suppliers s ON s.supplier_id = sp.supplier_id
WHERE sp.product_id % 4 = 0
ORDER BY p.sku, s.supplier_code, sp.valid_from
LIMIT 50;

-- Q65 | Difficulty: Medium | Topic: Wastage Value per Category (Business Q15)
-- Business question: How much stock value was lost to wastage per root category and reason?
WITH RECURSIVE cat_root AS (
  SELECT category_id, name AS root_name
  FROM core.categories
  WHERE parent_category_id IS NULL
  UNION ALL
  SELECT c.category_id, cr.root_name
  FROM core.categories c
  INNER JOIN cat_root cr ON cr.category_id = c.parent_category_id
)
SELECT
  cr.root_name AS category,
  wr.reason,
  COUNT(*)     AS wastage_events,
  SUM(wr.quantity) AS units_wasted,
  SUM(wr.quantity * wr.unit_cost_loss) AS loss_value_inr
FROM core.wastage_records wr
INNER JOIN core.products p ON p.product_id   = wr.product_id
INNER JOIN cat_root cr     ON cr.category_id = p.category_id
GROUP BY cr.root_name, wr.reason
ORDER BY loss_value_inr DESC;

-- Q66 | Difficulty: Medium | Topic: Return Rate by Product (Business Q16)
-- Business question: Which products have the highest return rates by quantity and refund value?
WITH sold AS (
  SELECT product_id, SUM(quantity) AS sold_qty, SUM(quantity * unit_price) AS sold_value
  FROM core.order_items
  GROUP BY product_id
  HAVING SUM(quantity) >= 50
),
returned AS (
  SELECT
    oi.product_id,
    SUM(ri.quantity)      AS returned_qty,
    SUM(ri.refund_amount) AS refund_value
  FROM core.return_items ri
  INNER JOIN core.order_items oi ON oi.order_item_id = ri.order_item_id
  GROUP BY oi.product_id
)
SELECT
  p.sku,
  p.name,
  s.sold_qty,
  COALESCE(r.returned_qty, 0) AS returned_qty,
  ROUND(100.0 * COALESCE(r.returned_qty, 0) / s.sold_qty, 2) AS return_rate_pct,
  COALESCE(r.refund_value, 0.00) AS refund_value
FROM sold s
INNER JOIN core.products p ON p.product_id = s.product_id
LEFT JOIN returned r       ON r.product_id = s.product_id
ORDER BY return_rate_pct DESC, refund_value DESC
LIMIT 30;

-- Q67 | Difficulty: Easy | Topic: Out-of-Stock Cancellations & Failure Log (Business Q17)
-- Business question: Count orders cancelled due to OUT_OF_STOCK plus captured try_place_order failures.
SELECT
  w.warehouse_code,
  w.city,
  COUNT(o.order_id) AS cancelled_oos_orders,
  COALESCE(f.logged_failures, 0) AS try_place_order_failures
FROM core.warehouses w
LEFT JOIN core.orders o
  ON o.warehouse_id = w.warehouse_id
 AND o.status = 'CANCELLED'
 AND o.cancellation_reason = 'OUT_OF_STOCK'
LEFT JOIN (
  SELECT warehouse_id, COUNT(*) AS logged_failures
  FROM audit.order_failures
  GROUP BY warehouse_id
) f ON f.warehouse_id = w.warehouse_id
WHERE w.warehouse_type = 'DARK_STORE'
GROUP BY w.warehouse_code, w.city, f.logged_failures
ORDER BY cancelled_oos_orders DESC;

-- Q68 | Difficulty: Hard | Topic: Market Basket Self-Join (Business Q8)
-- Business question: Which pairs of distinct products are bought together most frequently?
SELECT
  p1.sku  AS sku_a,
  p1.name AS product_a,
  p2.sku  AS sku_b,
  p2.name AS product_b,
  COUNT(*) AS co_occurrence_orders
FROM core.order_items a
INNER JOIN core.order_items b
  ON b.order_id   = a.order_id
 AND b.product_id > a.product_id
INNER JOIN core.products p1 ON p1.product_id = a.product_id
INNER JOIN core.products p2 ON p2.product_id = b.product_id
GROUP BY p1.sku, p1.name, p2.sku, p2.name
ORDER BY co_occurrence_orders DESC
LIMIT 25;

-- Q69 | Difficulty: Medium | Topic: Single-Order Customers (Business Q9)
-- Business question: List customers who placed exactly one non-cancelled order.
SELECT
  c.customer_id,
  c.full_name,
  c.phone,
  MIN(o.order_number) AS only_order_number,
  MIN(o.placed_at)    AS ordered_at,
  SUM(o.total_amount) AS order_value
FROM core.customers c
INNER JOIN core.orders o ON o.customer_id = c.customer_id
WHERE o.status <> 'CANCELLED'
GROUP BY c.customer_id, c.full_name, c.phone
HAVING COUNT(*) = 1
ORDER BY ordered_at DESC
LIMIT 50;

-- Q70 | Difficulty: Hard | Topic: Monthly Cohort Retention
-- Business question: Group customers by their first-order month and measure repeat activity in months +0..+5.
WITH first_order AS (
  SELECT
    customer_id,
    date_trunc('month', MIN(placed_at))::date AS cohort_month
  FROM core.orders
  WHERE status <> 'CANCELLED'
  GROUP BY customer_id
),
activity AS (
  SELECT DISTINCT
    o.customer_id,
    fo.cohort_month,
    ((EXTRACT(YEAR FROM o.placed_at)::INT - EXTRACT(YEAR FROM fo.cohort_month)::INT) * 12
     + (EXTRACT(MONTH FROM o.placed_at)::INT - EXTRACT(MONTH FROM fo.cohort_month)::INT)) AS month_offset
  FROM core.orders o
  INNER JOIN first_order fo ON fo.customer_id = o.customer_id
  WHERE o.status <> 'CANCELLED'
)
SELECT
  cohort_month,
  COUNT(DISTINCT customer_id) FILTER (WHERE month_offset = 0) AS m0_cohort_size,
  COUNT(DISTINCT customer_id) FILTER (WHERE month_offset = 1) AS m1_active,
  COUNT(DISTINCT customer_id) FILTER (WHERE month_offset = 2) AS m2_active,
  COUNT(DISTINCT customer_id) FILTER (WHERE month_offset = 3) AS m3_active,
  COUNT(DISTINCT customer_id) FILTER (WHERE month_offset = 4) AS m4_active,
  COUNT(DISTINCT customer_id) FILTER (WHERE month_offset = 5) AS m5_active
FROM activity
GROUP BY cohort_month
ORDER BY cohort_month;

-- Q71 | Difficulty: Medium | Topic: Purchase-Order Lifecycle Duration
-- Business question: Measure average hours from PO creation to first/final GRN receipt per supplier.
SELECT
  s.supplier_code,
  s.name AS supplier_name,
  COUNT(DISTINCT po.po_id) AS completed_pos,
  ROUND(AVG(EXTRACT(EPOCH FROM (g.received_at - po.ordered_at)) / 3600.0)::numeric, 2) AS avg_hours_to_receive,
  ROUND(MIN(EXTRACT(EPOCH FROM (g.received_at - po.ordered_at)) / 3600.0)::numeric, 2) AS min_hours,
  ROUND(MAX(EXTRACT(EPOCH FROM (g.received_at - po.ordered_at)) / 3600.0)::numeric, 2) AS max_hours
FROM core.purchase_orders po
INNER JOIN core.grns g      ON g.po_id       = po.po_id
INNER JOIN core.suppliers s ON s.supplier_id = po.supplier_id
WHERE po.status = 'RECEIVED'
GROUP BY s.supplier_code, s.name
ORDER BY avg_hours_to_receive DESC
LIMIT 25;

-- Q72 | Difficulty: Medium | Topic: Audit History Inspection (Business Q19)
-- Business question: Retrieve the full trigger-captured audit change history for products and purchase orders.
SELECT
  log_id,
  table_name,
  operation,
  changed_by,
  changed_at,
  old_data,
  new_data
FROM audit.change_log
WHERE table_name IN ('core.products', 'core.purchase_orders')
ORDER BY changed_at DESC, log_id DESC
LIMIT 50;

-- Q73 | Difficulty: Medium | Topic: Ledger vs Derived Cache Reconciliation
-- Business question: List any (warehouse, product, batch) mismatches between stock_movements and stock_levels.
WITH ledger AS (
  SELECT
    warehouse_id,
    product_id,
    batch_id,
    SUM(quantity)::INT AS ledger_qty
  FROM core.stock_movements
  GROUP BY warehouse_id, product_id, batch_id
)
SELECT
  COALESCE(l.warehouse_id, sl.warehouse_id) AS warehouse_id,
  COALESCE(l.product_id, sl.product_id)     AS product_id,
  COALESCE(l.batch_id, sl.batch_id)         AS batch_id,
  COALESCE(l.ledger_qty, 0)                 AS ledger_qty,
  COALESCE(sl.quantity, 0)                  AS stock_level_qty
FROM ledger l
FULL OUTER JOIN core.stock_levels sl
  ON sl.warehouse_id = l.warehouse_id
 AND sl.product_id   = l.product_id
 AND sl.batch_id     = l.batch_id
WHERE COALESCE(l.ledger_qty, 0) <> COALESCE(sl.quantity, 0);

-- Q74 | Difficulty: Medium | Topic: Unsold Received Batches (Expiry Risk Candidates)
-- Business question: Find batches received via GRN that currently have zero SALE movements in stock_movements.
SELECT
  b.batch_id,
  b.batch_code,
  p.sku,
  p.name AS product_name,
  b.mfg_date,
  b.expiry_date,
  COALESCE(SUM(sl.quantity), 0) AS remaining_stock
FROM core.batches b
INNER JOIN core.products p      ON p.product_id = b.product_id
LEFT JOIN core.stock_levels sl  ON sl.batch_id  = b.batch_id
WHERE NOT EXISTS (
  SELECT 1
  FROM core.stock_movements sm
  WHERE sm.batch_id      = b.batch_id
    AND sm.movement_type = 'SALE'
)
GROUP BY b.batch_id, b.batch_code, p.sku, p.name, b.mfg_date, b.expiry_date
HAVING COALESCE(SUM(sl.quantity), 0) > 0
ORDER BY b.expiry_date ASC
LIMIT 40;

-- Q75 | Difficulty: Hard | Topic: Executive Store Summary
-- Business question: Produce a single store scorecard combining revenue, orders, AOV, wastage, and stock on hand.
WITH order_stats AS (
  SELECT
    warehouse_id,
    COUNT(*) FILTER (WHERE status <> 'CANCELLED') AS valid_orders,
    COUNT(*) FILTER (WHERE status = 'CANCELLED')  AS cancelled_orders,
    SUM(total_amount) FILTER (WHERE status <> 'CANCELLED') AS revenue,
    ROUND(AVG(total_amount) FILTER (WHERE status <> 'CANCELLED'), 2) AS aov
  FROM core.orders
  GROUP BY warehouse_id
),
wastage_stats AS (
  SELECT
    warehouse_id,
    SUM(quantity)                  AS wasted_units,
    SUM(quantity * unit_cost_loss) AS wastage_value
  FROM core.wastage_records
  GROUP BY warehouse_id
),
stock_stats AS (
  SELECT
    warehouse_id,
    SUM(quantity) AS current_units
  FROM core.stock_levels
  GROUP BY warehouse_id
)
SELECT
  w.warehouse_code,
  w.name AS store_name,
  w.city,
  COALESCE(os.valid_orders, 0)     AS valid_orders,
  COALESCE(os.cancelled_orders, 0) AS cancelled_orders,
  COALESCE(os.revenue, 0.00)       AS revenue,
  COALESCE(os.aov, 0.00)           AS avg_order_value,
  COALESCE(ws.wasted_units, 0)     AS wasted_units,
  COALESCE(ws.wastage_value, 0.00) AS wastage_value,
  COALESCE(ss.current_units, 0)    AS ending_stock_units
FROM core.warehouses w
LEFT JOIN order_stats os   ON os.warehouse_id = w.warehouse_id
LEFT JOIN wastage_stats ws ON ws.warehouse_id = w.warehouse_id
LEFT JOIN stock_stats ss   ON ss.warehouse_id = w.warehouse_id
WHERE w.warehouse_type = 'DARK_STORE'
ORDER BY revenue DESC;
