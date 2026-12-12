-- 008_audit_staging.sql
-- Audit logging, ETL run tracking, rejected rows, and unconstrained staging landing tables.

CREATE TABLE audit.etl_run_log (
  run_id        BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  pipeline_name VARCHAR(80) NOT NULL,
  source_file   VARCHAR(255) NOT NULL,
  status        VARCHAR(20) NOT NULL
                  CONSTRAINT chk_etl_run_status CHECK (status IN ('RUNNING', 'SUCCEEDED', 'FAILED')),
  rows_read     INT NOT NULL DEFAULT 0 CHECK (rows_read >= 0),
  rows_loaded   INT NOT NULL DEFAULT 0 CHECK (rows_loaded >= 0),
  rows_rejected INT NOT NULL DEFAULT 0 CHECK (rows_rejected >= 0),
  started_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  finished_at   TIMESTAMPTZ
);

COMMENT ON TABLE audit.etl_run_log IS 'Execution telemetry for idempotent ETL batches.';

CREATE TABLE audit.rejected_rows (
  reject_id    BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  run_id       BIGINT NOT NULL REFERENCES audit.etl_run_log(run_id),
  source_table VARCHAR(80) NOT NULL,
  row_number   INT NOT NULL CHECK (row_number > 0),
  raw_payload  JSONB NOT NULL,
  error_reason TEXT NOT NULL,
  rejected_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE audit.rejected_rows IS 'Quarantined malformed rows captured during ETL validation.';

CREATE TABLE audit.audit_log (
  audit_id    BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  schema_name VARCHAR(63) NOT NULL,
  table_name  VARCHAR(63) NOT NULL,
  operation   VARCHAR(10) NOT NULL
                CONSTRAINT chk_audit_operation CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE')),
  record_pk   JSONB NOT NULL,
  old_row     JSONB,
  new_row     JSONB,
  changed_by  VARCHAR(63) NOT NULL DEFAULT current_user,
  changed_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE audit.audit_log IS 'Immutable row-level change history for critical inventory and pricing tables.';

CREATE TABLE staging.stg_products (
  ingest_batch_id VARCHAR(64) NOT NULL,
  sku             TEXT,
  name            TEXT,
  category_path   TEXT,
  brand_name      TEXT,
  unit_of_measure TEXT,
  mrp             TEXT,
  selling_price   TEXT,
  reorder_level   TEXT,
  loaded_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE staging.stg_products IS 'Unconstrained landing table for raw product CSV feeds.';

CREATE TABLE staging.stg_orders (
  ingest_batch_id VARCHAR(64) NOT NULL,
  order_number    TEXT,
  customer_phone  TEXT,
  warehouse_code  TEXT,
  sku             TEXT,
  quantity        TEXT,
  unit_price      TEXT,
  placed_at       TEXT,
  loaded_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE staging.stg_orders IS 'Unconstrained landing table for raw order CSV feeds.';

CREATE TABLE staging.stg_stock_movements (
  ingest_batch_id VARCHAR(64) NOT NULL,
  warehouse_code  TEXT,
  sku             TEXT,
  batch_code      TEXT,
  movement_type   TEXT,
  quantity        TEXT,
  moved_at        TEXT,
  loaded_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE staging.stg_stock_movements IS 'Unconstrained landing table for raw inventory adjustment feeds.';
