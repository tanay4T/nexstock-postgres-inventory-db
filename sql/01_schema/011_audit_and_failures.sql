-- 011_audit_and_failures.sql
-- Day 13 & Day 14: Generic audit.change_log table, audit.order_failures log, and document sequences.

CREATE TABLE IF NOT EXISTS audit.change_log (
  log_id     BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  table_name TEXT NOT NULL,
  operation  TEXT NOT NULL CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE')),
  old_data   JSONB,
  new_data   JSONB,
  changed_by TEXT NOT NULL DEFAULT current_user,
  changed_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE audit.change_log IS 'Trigger-populated row change history for master and workflow tables (answers Q19).';
COMMENT ON COLUMN audit.change_log.log_id IS 'Surrogate primary key for change log entry.';
COMMENT ON COLUMN audit.change_log.table_name IS 'Schema-qualified table name (TG_TABLE_SCHEMA.TG_TABLE_NAME).';
COMMENT ON COLUMN audit.change_log.operation IS 'DML operation: INSERT, UPDATE, or DELETE.';
COMMENT ON COLUMN audit.change_log.old_data IS 'JSONB snapshot of row before UPDATE or DELETE.';
COMMENT ON COLUMN audit.change_log.new_data IS 'JSONB snapshot of row after INSERT or UPDATE.';
COMMENT ON COLUMN audit.change_log.changed_by IS 'Database user executing the change.';
COMMENT ON COLUMN audit.change_log.changed_at IS 'Timestamp when change was logged.';

CREATE INDEX IF NOT EXISTS idx_change_log_table_time
  ON audit.change_log (table_name, changed_at DESC);

CREATE TABLE IF NOT EXISTS audit.order_failures (
  failure_id      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  customer_id     INT NOT NULL,
  warehouse_id    INT NOT NULL,
  requested_items JSONB NOT NULL,
  error_message   TEXT NOT NULL,
  failed_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE audit.order_failures IS 'Captures order placement failures (e.g. out-of-stock exceptions) from core.try_place_order (answers Q17).';
COMMENT ON COLUMN audit.order_failures.failure_id IS 'Surrogate primary key for order failure record.';
COMMENT ON COLUMN audit.order_failures.customer_id IS 'Customer attempting the order.';
COMMENT ON COLUMN audit.order_failures.warehouse_id IS 'Target dark store.';
COMMENT ON COLUMN audit.order_failures.requested_items IS 'Requested JSONB items payload.';
COMMENT ON COLUMN audit.order_failures.error_message IS 'Captured SQLERRM explaining why order failed.';
COMMENT ON COLUMN audit.order_failures.failed_at IS 'Timestamp of failed attempt.';

CREATE SEQUENCE IF NOT EXISTS core.order_number_seq START 1000000;
CREATE SEQUENCE IF NOT EXISTS core.po_number_seq START 100000;
CREATE SEQUENCE IF NOT EXISTS core.grn_number_seq START 100000;
CREATE SEQUENCE IF NOT EXISTS core.return_number_seq START 100000;
CREATE SEQUENCE IF NOT EXISTS core.batch_seq START 100000;
