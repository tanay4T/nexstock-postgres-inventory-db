-- 008_keyset_pagination.sql
-- Day 18: Composite index supporting keyset pagination (warehouse_id, placed_at DESC, order_id DESC).

CREATE INDEX IF NOT EXISTS idx_orders_wh_placed_id
  ON core.orders (warehouse_id, placed_at DESC, order_id DESC);
