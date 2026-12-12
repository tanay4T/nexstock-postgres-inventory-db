-- 001_operational_views.sql
-- Day 11: Live operational views and updatable view with WITH CHECK OPTION.

CREATE OR REPLACE VIEW core.v_current_stock AS
SELECT
  w.warehouse_id,
  w.warehouse_code,
  w.name AS store_name,
  w.city,
  p.product_id,
  p.sku,
  p.name AS product_name,
  COALESCE(SUM(sl.quantity), 0)::BIGINT AS total_quantity,
  COALESCE(SUM(sl.reserved_quantity), 0)::BIGINT AS reserved_quantity,
  COALESCE(SUM(sl.quantity - sl.reserved_quantity), 0)::BIGINT AS available_quantity
FROM core.stock_levels sl
INNER JOIN core.warehouses w ON w.warehouse_id = sl.warehouse_id
INNER JOIN core.products p   ON p.product_id   = sl.product_id
GROUP BY w.warehouse_id, w.warehouse_code, w.name, w.city, p.product_id, p.sku, p.name;

COMMENT ON VIEW core.v_current_stock IS 'Live total and available stock per warehouse and product summed across batches (Q1).';

CREATE OR REPLACE VIEW core.v_reorder_alerts AS
SELECT
  w.warehouse_id,
  w.warehouse_code,
  w.name AS store_name,
  w.city,
  p.product_id,
  p.sku,
  p.name AS product_name,
  COALESCE(SUM(sl.quantity - sl.reserved_quantity), 0)::BIGINT AS available_quantity,
  p.reorder_level
FROM core.warehouses w
CROSS JOIN core.products p
LEFT JOIN core.stock_levels sl
  ON sl.warehouse_id = w.warehouse_id
 AND sl.product_id   = p.product_id
WHERE w.warehouse_type = 'DARK_STORE'
  AND w.is_active = TRUE
  AND p.is_active = TRUE
GROUP BY w.warehouse_id, w.warehouse_code, w.name, w.city, p.product_id, p.sku, p.name, p.reorder_level
HAVING COALESCE(SUM(sl.quantity - sl.reserved_quantity), 0) < p.reorder_level;

COMMENT ON VIEW core.v_reorder_alerts IS 'Dark-store SKUs whose current available stock is strictly below reorder_level (Q2).';

CREATE OR REPLACE VIEW core.v_expiring_batches AS
SELECT
  w.warehouse_id,
  w.warehouse_code,
  w.name AS store_name,
  p.product_id,
  p.sku,
  p.name AS product_name,
  b.batch_id,
  b.batch_code,
  b.expiry_date,
  (b.expiry_date - CURRENT_DATE) AS days_until_expiry,
  sl.quantity AS units_on_hand,
  (sl.quantity * b.unit_cost) AS cost_value_at_risk
FROM core.stock_levels sl
INNER JOIN core.batches b    ON b.batch_id     = sl.batch_id
INNER JOIN core.products p   ON p.product_id   = sl.product_id
INNER JOIN core.warehouses w ON w.warehouse_id = sl.warehouse_id
WHERE sl.quantity > 0
  AND b.expiry_date <= CURRENT_DATE + 7;

COMMENT ON VIEW core.v_expiring_batches IS 'Stocked batches expiring within 7 days or already expired (Q3).';

CREATE OR REPLACE VIEW core.v_order_summary AS
SELECT
  o.order_id,
  o.order_number,
  o.status,
  o.placed_at,
  o.delivered_at,
  o.total_amount,
  c.customer_id,
  c.full_name AS customer_name,
  c.phone     AS customer_phone,
  w.warehouse_id,
  w.warehouse_code,
  w.name      AS store_name,
  w.city,
  COUNT(oi.order_item_id) AS line_count,
  COALESCE(SUM(oi.quantity), 0) AS total_units
FROM core.orders o
INNER JOIN core.customers c   ON c.customer_id  = o.customer_id
INNER JOIN core.warehouses w  ON w.warehouse_id = o.warehouse_id
LEFT JOIN core.order_items oi ON oi.order_id    = o.order_id
GROUP BY
  o.order_id, o.order_number, o.status, o.placed_at, o.delivered_at, o.total_amount,
  c.customer_id, c.full_name, c.phone, w.warehouse_id, w.warehouse_code, w.name, w.city;

COMMENT ON VIEW core.v_order_summary IS 'Order header joined with customer, dark store, and item count summary.';

CREATE OR REPLACE VIEW core.v_active_stores AS
SELECT
  warehouse_id,
  warehouse_code,
  name,
  warehouse_type,
  city,
  locality,
  is_active
FROM core.warehouses
WHERE is_active = TRUE
WITH CHECK OPTION;

COMMENT ON VIEW core.v_active_stores IS 'Updatable view of active facilities; WITH CHECK OPTION rejects inserting or updating is_active = FALSE.';
