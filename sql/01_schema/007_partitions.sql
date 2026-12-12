-- 007_partitions.sql
-- Creates 12 monthly partitions for 2026 plus a default catch-all partition on core.stock_movements.

DO $$
DECLARE
  m DATE := DATE '2026-01-01';
BEGIN
  WHILE m < DATE '2027-01-01' LOOP
    EXECUTE format(
      'CREATE TABLE IF NOT EXISTS core.stock_movements_%s PARTITION OF core.stock_movements
       FOR VALUES FROM (%L) TO (%L);',
      to_char(m, 'YYYY_MM'),
      m::timestamptz,
      (m + INTERVAL '1 month')::timestamptz
    );
    m := (m + INTERVAL '1 month')::DATE;
  END LOOP;
END $$;

CREATE TABLE IF NOT EXISTS core.stock_movements_default
  PARTITION OF core.stock_movements DEFAULT;

COMMENT ON TABLE core.stock_movements_default IS 'Catch-all partition for stock movements outside pre-created 2026 monthly bounds.';
