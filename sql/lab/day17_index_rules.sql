-- day17_index_rules.sql
-- Demonstrates the 4 PostgreSQL indexing rules from Day 17.

-- Rule 1: Leftmost prefix on composite index idx_sm_wh_prod_time (warehouse_id, product_id, moved_at DESC)
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT movement_id, moved_at, quantity
FROM core.stock_movements
WHERE warehouse_id = 2 AND product_id = 42
  AND moved_at >= TIMESTAMPTZ '2026-11-01+00'
  AND moved_at <  TIMESTAMPTZ '2026-12-01+00';

EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT COUNT(*)
FROM core.stock_movements
WHERE moved_at >= TIMESTAMPTZ '2026-11-15+00'
  AND moved_at <  TIMESTAMPTZ '2026-11-16+00';

-- Rule 2: Index-only scan needs a clean visibility map (check Heap Fetches after VACUUM)
VACUUM core.stock_levels;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT warehouse_id, quantity
FROM core.stock_levels
WHERE product_id = 42;

-- Rule 3: Expression index exact match + immutable timezone-converted date expression
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT customer_id, full_name
FROM core.customers
WHERE lower(email) = 'cust12345@nexstock.in';

-- Rule 4: Low-selectivity column (movement_type = 'SALE' is ~45% of 1M rows -> planner prefers Seq Scan)
CREATE INDEX IF NOT EXISTS idx_sm_movement_type_test ON core.stock_movements (movement_type);
ANALYZE core.stock_movements;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT COUNT(*) FROM core.stock_movements WHERE movement_type = 'SALE';
DROP INDEX IF EXISTS core.idx_sm_movement_type_test;
