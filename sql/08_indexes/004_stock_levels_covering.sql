-- 004_stock_levels_covering.sql
-- Day 17: Covering index enabling Index Only Scan on P01.

CREATE INDEX IF NOT EXISTS idx_sl_product_cov
  ON core.stock_levels (product_id)
  INCLUDE (warehouse_id, quantity);
