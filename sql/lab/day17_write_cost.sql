-- day17_write_cost.sql
-- Measures index write amplification (100k inserts with 0 indexes vs 4 indexes) and lists index sizes.

DROP TABLE IF EXISTS lab.movements_write_test;
CREATE TABLE lab.movements_write_test (LIKE core.stock_movements);

\timing on
INSERT INTO lab.movements_write_test
SELECT * FROM core.stock_movements LIMIT 100000;

TRUNCATE lab.movements_write_test;
CREATE INDEX idx_wt_wh_prod_time ON lab.movements_write_test (warehouse_id, product_id, moved_at DESC);
CREATE INDEX idx_wt_ref          ON lab.movements_write_test (reference_type, reference_id);
CREATE INDEX idx_wt_batch        ON lab.movements_write_test (batch_id);
CREATE INDEX idx_wt_type         ON lab.movements_write_test (movement_type);

INSERT INTO lab.movements_write_test
SELECT * FROM core.stock_movements LIMIT 100000;
\timing off

DROP TABLE IF EXISTS lab.movements_write_test;

-- Size of all Day 17 indexes on core
SELECT
  relname AS table_name,
  indexrelname AS index_name,
  idx_scan,
  pg_size_pretty(pg_relation_size(indexrelid)) AS index_size
FROM pg_stat_user_indexes
WHERE schemaname = 'core'
  AND indexrelname LIKE 'idx_%'
ORDER BY pg_relation_size(indexrelid) DESC;
