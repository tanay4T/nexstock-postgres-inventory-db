-- 002_ledger_wh_prod_time.sql
-- Day 17: Composite index for partitioned ledger (equality columns first, range column last) (P02).

CREATE INDEX IF NOT EXISTS idx_sm_wh_prod_time
  ON core.stock_movements (warehouse_id, product_id, moved_at DESC);
