-- 001_unique_guards.sql
-- Unique partial indexes that enforce domain invariants (SCD Type 2 single current row, single open alert).
-- Kept active in baseline; secondary performance indexes live in sql/08_indexes/.

CREATE UNIQUE INDEX IF NOT EXISTS uidx_product_prices_current
  ON core.product_prices (product_id)
  WHERE is_current = TRUE;

CREATE UNIQUE INDEX IF NOT EXISTS uidx_supplier_products_current
  ON core.supplier_products (supplier_id, product_id)
  WHERE is_current = TRUE;

CREATE UNIQUE INDEX IF NOT EXISTS uidx_reorder_alerts_open
  ON core.reorder_alerts (warehouse_id, product_id)
  WHERE status = 'OPEN';
