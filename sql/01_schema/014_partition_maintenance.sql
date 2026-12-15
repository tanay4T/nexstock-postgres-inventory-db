-- 014_partition_maintenance.sql
-- Phase 6: Automated monthly partition maintenance and deterministic UTC session timezone.

SET TIME ZONE 'UTC';

DO $$
BEGIN
  EXECUTE format('ALTER DATABASE %I SET timezone = %L', current_database(), 'UTC');
END $$;

CREATE OR REPLACE FUNCTION core.ensure_partitions(p_from DATE, p_months INT)
RETURNS INT
LANGUAGE plpgsql
AS $$
DECLARE
  m       DATE := date_trunc('month', p_from)::date;
  created INT  := 0;
BEGIN
  IF p_months <= 0 THEN
    RETURN 0;
  END IF;

  FOR i IN 0 .. p_months - 1 LOOP
    IF to_regclass(format('core.stock_movements_%s', to_char(m, 'YYYY_MM'))) IS NULL THEN
      EXECUTE format(
        'CREATE TABLE core.stock_movements_%s PARTITION OF core.stock_movements FOR VALUES FROM (%L) TO (%L)',
        to_char(m, 'YYYY_MM'),
        m::timestamptz,
        (m + INTERVAL '1 month')::timestamptz
      );
      created := created + 1;
    END IF;
    m := (m + INTERVAL '1 month')::date;
  END LOOP;

  RETURN created;
END;
$$;

COMMENT ON FUNCTION core.ensure_partitions(DATE, INT) IS 'Idempotently creates monthly RANGE partitions on core.stock_movements starting at p_from for p_months.';

-- Ensure current + next 3 months exist immediately during schema build
SELECT core.ensure_partitions(CURRENT_DATE, 4);
