-- day17_brin_demo.sql
-- Demonstrates BRIN vs B-tree size & effectiveness on physically ordered vs random-order 1M-row copies.

DROP TABLE IF EXISTS lab.movements_copy;
DROP TABLE IF EXISTS lab.movements_copy_rand;

CREATE TABLE lab.movements_copy AS
SELECT * FROM core.stock_movements ORDER BY moved_at;
ANALYZE lab.movements_copy;

SELECT tablename, attname, round(correlation::numeric, 4) AS correlation
FROM pg_stats
WHERE schemaname = 'lab' AND tablename = 'movements_copy' AND attname = 'moved_at';

CREATE INDEX idx_copy_btree ON lab.movements_copy (moved_at);
CREATE INDEX idx_copy_brin  ON lab.movements_copy USING BRIN (moved_at);

SELECT
  pg_size_pretty(pg_relation_size('lab.movements_copy')) AS table_size,
  pg_size_pretty(pg_relation_size('lab.idx_copy_btree')) AS btree_size,
  pg_size_pretty(pg_relation_size('lab.idx_copy_brin'))  AS brin_size;

EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT COUNT(*) FROM lab.movements_copy
WHERE moved_at >= TIMESTAMPTZ '2026-06-01+00' AND moved_at < TIMESTAMPTZ '2026-06-08+00';

-- Random-ordered copy: correlation drops near 0 and BRIN degrades
CREATE TABLE lab.movements_copy_rand AS
SELECT * FROM core.stock_movements ORDER BY random();
ANALYZE lab.movements_copy_rand;

SELECT tablename, attname, round(correlation::numeric, 4) AS correlation
FROM pg_stats
WHERE schemaname = 'lab' AND tablename = 'movements_copy_rand' AND attname = 'moved_at';

CREATE INDEX idx_copy_rand_brin ON lab.movements_copy_rand USING BRIN (moved_at);

EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT COUNT(*) FROM lab.movements_copy_rand
WHERE moved_at >= TIMESTAMPTZ '2026-06-01+00' AND moved_at < TIMESTAMPTZ '2026-06-08+00';
