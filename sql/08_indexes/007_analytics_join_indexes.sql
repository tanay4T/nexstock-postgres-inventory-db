-- 007_analytics_join_indexes.sql
-- Day 17: Store-month revenue, supplier receiving, and ledger reference indexes (P06, P10).
-- Note: idx_po_supplier_expected was evaluated and dropped after pg_stat_user_indexes confirmed 0 scans.

CREATE INDEX IF NOT EXISTS idx_orders_wh_placed
  ON core.orders (warehouse_id, placed_at DESC)
  INCLUDE (status, total_amount);

CREATE INDEX IF NOT EXISTS idx_grns_po_id
  ON core.grns (po_id);

CREATE INDEX IF NOT EXISTS idx_stock_movements_ref
  ON core.stock_movements (reference_type, reference_id);
