-- sanity.sql
-- Day 8 verification suite: row counts, orphan checks, negative stock checks,
-- and exact reconciliation between stock_movements ledger and stock_levels.

-- 1. Core row counts
SELECT 'categories' AS table_name, COUNT(*) AS row_count FROM core.categories
UNION ALL SELECT 'brands',               COUNT(*) FROM core.brands
UNION ALL SELECT 'products',             COUNT(*) FROM core.products
UNION ALL SELECT 'product_prices',       COUNT(*) FROM core.product_prices
UNION ALL SELECT 'warehouses',           COUNT(*) FROM core.warehouses
UNION ALL SELECT 'suppliers',            COUNT(*) FROM core.suppliers
UNION ALL SELECT 'purchase_orders',      COUNT(*) FROM core.purchase_orders
UNION ALL SELECT 'purchase_order_items', COUNT(*) FROM core.purchase_order_items
UNION ALL SELECT 'batches',              COUNT(*) FROM core.batches
UNION ALL SELECT 'customers',            COUNT(*) FROM core.customers
UNION ALL SELECT 'orders',               COUNT(*) FROM core.orders
UNION ALL SELECT 'order_items',          COUNT(*) FROM core.order_items
UNION ALL SELECT 'stock_movements',      COUNT(*) FROM core.stock_movements
UNION ALL SELECT 'stock_levels',         COUNT(*) FROM core.stock_levels
UNION ALL SELECT 'reorder_alerts',       COUNT(*) FROM core.reorder_alerts
ORDER BY table_name;

-- 2. Validation assertions (each must find 0 problems)
DO $$
DECLARE
  v_neg_stock       BIGINT;
  v_orphan_oi       BIGINT;
  v_orphan_sm       BIGINT;
  v_mismatch_ledger BIGINT;
  v_movements_cnt   BIGINT;
BEGIN
  SELECT COUNT(*) INTO v_movements_cnt FROM core.stock_movements;
  IF v_movements_cnt < 950000 THEN
    RAISE EXCEPTION 'Expected ~1,000,000 stock_movements rows, found %', v_movements_cnt;
  END IF;

  SELECT COUNT(*) INTO v_neg_stock FROM core.stock_levels WHERE quantity < 0;
  IF v_neg_stock > 0 THEN
    RAISE EXCEPTION 'Found % negative stock_levels rows!', v_neg_stock;
  END IF;

  SELECT COUNT(*) INTO v_orphan_oi
  FROM core.order_items oi
  LEFT JOIN core.orders o USING (order_id)
  WHERE o.order_id IS NULL;
  IF v_orphan_oi > 0 THEN
    RAISE EXCEPTION 'Found % orphan order_items!', v_orphan_oi;
  END IF;

  SELECT COUNT(*) INTO v_orphan_sm
  FROM core.stock_movements sm
  LEFT JOIN core.batches b ON b.batch_id = sm.batch_id AND b.product_id = sm.product_id
  WHERE b.batch_id IS NULL;
  IF v_orphan_sm > 0 THEN
    RAISE EXCEPTION 'Found % stock_movements with invalid (batch_id, product_id)!', v_orphan_sm;
  END IF;

  WITH ledger AS (
    SELECT warehouse_id, product_id, batch_id, SUM(quantity)::INT AS ledger_qty
    FROM core.stock_movements
    GROUP BY warehouse_id, product_id, batch_id
  )
  SELECT COUNT(*) INTO v_mismatch_ledger
  FROM ledger l
  FULL OUTER JOIN core.stock_levels sl
    ON sl.warehouse_id = l.warehouse_id
   AND sl.product_id   = l.product_id
   AND sl.batch_id     = l.batch_id
  WHERE COALESCE(l.ledger_qty, 0) <> COALESCE(sl.quantity, 0);

  IF v_mismatch_ledger > 0 THEN
    RAISE EXCEPTION 'Ledger vs stock_levels mismatch on % rows!', v_mismatch_ledger;
  END IF;

  RAISE NOTICE 'SANITY PASSED: % stock_movements, 0 negative stock, 0 orphans, 100%% ledger reconciliation.', v_movements_cnt;
END $$;
