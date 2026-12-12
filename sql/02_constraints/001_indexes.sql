-- 001_indexes.sql
-- Secondary B-tree, partial, covering, and unique partial indexes.
-- Note: Executed after bulk data load (or via `make indexes`) for optimal load throughput.

-- Catalogue & pricing
CREATE UNIQUE INDEX IF NOT EXISTS uidx_product_prices_current
  ON core.product_prices (product_id)
  WHERE is_current = TRUE;

CREATE UNIQUE INDEX IF NOT EXISTS uidx_supplier_products_current
  ON core.supplier_products (supplier_id, product_id)
  WHERE is_current = TRUE;

CREATE INDEX IF NOT EXISTS idx_products_category_brand
  ON core.products (category_id, brand_id)
  INCLUDE (sku, name, selling_price, mrp);

-- Inventory, batches & partitioned stock ledger
CREATE INDEX IF NOT EXISTS idx_batches_product_expiry
  ON core.batches (product_id, expiry_date);

CREATE INDEX IF NOT EXISTS idx_stock_levels_product_wh
  ON core.stock_levels (product_id, warehouse_id)
  INCLUDE (quantity, reserved_quantity);

CREATE INDEX IF NOT EXISTS idx_stock_movements_wh_prod_moved
  ON core.stock_movements (warehouse_id, product_id, moved_at DESC);

CREATE INDEX IF NOT EXISTS idx_stock_movements_ref
  ON core.stock_movements (reference_type, reference_id);

CREATE UNIQUE INDEX IF NOT EXISTS uidx_reorder_alerts_open
  ON core.reorder_alerts (warehouse_id, product_id)
  WHERE status = 'OPEN';

-- Orders & sales
CREATE INDEX IF NOT EXISTS idx_orders_wh_placed
  ON core.orders (warehouse_id, placed_at DESC)
  INCLUDE (status, total_amount);

CREATE INDEX IF NOT EXISTS idx_orders_customer_placed
  ON core.orders (customer_id, placed_at);

CREATE INDEX IF NOT EXISTS idx_orders_active_partial
  ON core.orders (warehouse_id, status)
  WHERE status IN ('PLACED', 'PACKED', 'OUT_FOR_DELIVERY');

CREATE INDEX IF NOT EXISTS idx_order_items_order_product
  ON core.order_items (order_id, product_id)
  INCLUDE (quantity, unit_price);

CREATE INDEX IF NOT EXISTS idx_order_items_product
  ON core.order_items (product_id, order_id);

-- Audit
CREATE INDEX IF NOT EXISTS idx_audit_log_table_changed
  ON audit.audit_log (table_name, changed_at DESC);
