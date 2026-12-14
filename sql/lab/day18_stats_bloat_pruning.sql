-- day18_stats_bloat_pruning.sql
-- Extended statistics, stale statistics demo, pg_stat_statements top offenders,
-- MVCC bloat/vacuum, autovacuum tuning, and partition pruning proofs.

-- 1. Extended statistics & per-column histogram target
CREATE STATISTICS IF NOT EXISTS st_prod_cat_brand (dependencies)
  ON category_id, brand_id FROM core.products;
ANALYZE core.products;

ALTER TABLE core.order_items ALTER COLUMN product_id SET STATISTICS 1000;
ANALYZE core.order_items;

-- 2. Stale statistics demo on scratch table
DROP TABLE IF EXISTS lab.stats_demo;
CREATE TABLE lab.stats_demo AS
SELECT order_id, warehouse_id, placed_at, total_amount
FROM core.orders
WHERE warehouse_id <= 5;
CREATE INDEX idx_stats_demo_wh ON lab.stats_demo (warehouse_id);
ANALYZE lab.stats_demo;

-- Delete 95% of rows for warehouse 2 WITHOUT ANALYZE -> planner estimates old count
DELETE FROM lab.stats_demo WHERE warehouse_id = 2 AND order_id % 20 <> 0;
EXPLAIN (ANALYZE, COSTS OFF)
SELECT COUNT(*) FROM lab.stats_demo WHERE warehouse_id = 2;

ANALYZE lab.stats_demo;
EXPLAIN (ANALYZE, COSTS OFF)
SELECT COUNT(*) FROM lab.stats_demo WHERE warehouse_id = 2;
DROP TABLE IF EXISTS lab.stats_demo;

-- 3. MVCC Bloat & VACUUM vs VACUUM FULL demo
DROP TABLE IF EXISTS lab.products_bloat;
CREATE TABLE lab.products_bloat AS SELECT * FROM core.products;
ALTER TABLE lab.products_bloat SET (autovacuum_enabled = false);

SELECT pg_size_pretty(pg_relation_size('lab.products_bloat')) AS size_before_updates;
UPDATE lab.products_bloat SET name = name;
UPDATE lab.products_bloat SET name = name;
UPDATE lab.products_bloat SET name = name;
UPDATE lab.products_bloat SET name = name;
UPDATE lab.products_bloat SET name = name;

SELECT
  pg_size_pretty(pg_relation_size('lab.products_bloat')) AS size_after_5_updates,
  n_live_tup,
  n_dead_tup
FROM pg_stat_user_tables
WHERE relname = 'products_bloat';

VACUUM (VERBOSE) lab.products_bloat;
SELECT pg_size_pretty(pg_relation_size('lab.products_bloat')) AS size_after_vacuum;

VACUUM FULL lab.products_bloat;
SELECT pg_size_pretty(pg_relation_size('lab.products_bloat')) AS size_after_vacuum_full;
DROP TABLE IF EXISTS lab.products_bloat;

-- Tune autovacuum on high-churn core.stock_levels
ALTER TABLE core.stock_levels SET (autovacuum_vacuum_scale_factor = 0.02);

-- 4. Partition Pruning Proofs
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT COUNT(*) FROM core.stock_movements
WHERE moved_at >= TIMESTAMPTZ '2026-03-01 00:00:00+00'
  AND moved_at <  TIMESTAMPTZ '2026-04-01 00:00:00+00';

EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT COUNT(*) FROM core.stock_movements
WHERE date_trunc('month', moved_at AT TIME ZONE 'UTC') = TIMESTAMP '2026-03-01 00:00:00';

SET enable_partition_pruning = off;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT COUNT(*) FROM core.stock_movements
WHERE moved_at >= TIMESTAMPTZ '2026-03-01 00:00:00+00'
  AND moved_at <  TIMESTAMPTZ '2026-04-01 00:00:00+00';
RESET enable_partition_pruning;

-- Run-time pruning with prepared statement (Subplans Removed)
SET plan_cache_mode = force_generic_plan;
PREPARE q_pruning(timestamptz, timestamptz) AS
  SELECT COUNT(*) FROM core.stock_movements WHERE moved_at >= $1 AND moved_at < $2;
EXPLAIN (ANALYZE, COSTS OFF)
EXECUTE q_pruning('2026-03-01 00:00:00+00', '2026-04-01 00:00:00+00');
DEALLOCATE q_pruning;
RESET plan_cache_mode;

-- Sanity check: default partition must be empty
SELECT COUNT(*) AS default_partition_rows FROM core.stock_movements_default;
