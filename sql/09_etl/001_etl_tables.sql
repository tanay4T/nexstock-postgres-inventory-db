-- 001_etl_tables.sql
-- Day 21: All-TEXT staging tables, cleaned staging, ETL run log, and rejected rows.

CREATE TABLE IF NOT EXISTS staging.products_raw (
  row_num       BIGINT GENERATED ALWAYS AS IDENTITY,
  run_id        BIGINT NOT NULL,
  sku           TEXT,
  name          TEXT,
  brand         TEXT,
  category_path TEXT,
  mrp           TEXT,
  selling_price TEXT,
  reorder_level TEXT
);

COMMENT ON TABLE staging.products_raw IS 'All-TEXT landing table for raw product CSV feeds so malformed values never abort ingestion.';

CREATE TABLE IF NOT EXISTS staging.products_clean (
  run_id        BIGINT NOT NULL,
  row_num       BIGINT NOT NULL,
  sku           TEXT,
  name          TEXT,
  brand_id      INT,
  category_id   INT,
  mrp           NUMERIC(12,2),
  selling_price NUMERIC(12,2),
  reorder_level INT,
  reject_reason TEXT,
  PRIMARY KEY (run_id, row_num)
);

COMMENT ON TABLE staging.products_clean IS 'Typed and validated staging rows with accumulated per-row rejection reasons.';

-- Replace Phase 2 placeholder audit ETL tables with full Day 21 columns
DROP TABLE IF EXISTS audit.rejected_rows CASCADE;
DROP TABLE IF EXISTS audit.etl_run_log CASCADE;

CREATE TABLE audit.etl_run_log (
  run_id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  pipeline       TEXT NOT NULL,
  source_file    TEXT,
  file_sha256    TEXT,
  started_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  finished_at    TIMESTAMPTZ,
  status         TEXT NOT NULL DEFAULT 'RUNNING'
                   CHECK (status IN ('RUNNING', 'SUCCESS', 'FAILED')),
  rows_read      INT,
  rows_inserted  INT,
  rows_updated   INT,
  rows_unchanged INT,
  rows_rejected  INT,
  error_message  TEXT
);

COMMENT ON TABLE audit.etl_run_log IS 'Execution telemetry, SHA-256 idempotency tracking, and row reconciliation counts per ETL run.';

CREATE TABLE audit.rejected_rows (
  reject_id      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  run_id         BIGINT NOT NULL REFERENCES audit.etl_run_log(run_id),
  source_table   TEXT NOT NULL,
  source_row_num BIGINT,
  reason         TEXT NOT NULL,
  raw_data       JSONB NOT NULL,
  rejected_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_rejected_rows_run_id ON audit.rejected_rows (run_id);

COMMENT ON TABLE audit.rejected_rows IS 'Quarantined raw rows captured in JSONB with explicit validation failure reasons.';
