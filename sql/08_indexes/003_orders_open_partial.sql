-- 003_orders_open_partial.sql
-- Day 17: Partial index covering only active open picker-queue orders (P05).

CREATE INDEX IF NOT EXISTS idx_orders_open
  ON core.orders (warehouse_id, placed_at)
  WHERE status IN ('PLACED', 'PACKED');
