-- 002_scd2_prices_suppliers.sql
-- Day 22 Part B & C: SCD Type 2 enforcement on product_prices + trigger-driven supplier_history.

-- Ensure product_prices exclusion & uniqueness guards exist cleanly
CREATE UNIQUE INDEX IF NOT EXISTS uq_price_current
  ON core.product_prices (product_id)
  WHERE valid_to IS NULL;

-- Day 22 Part C: SCD Type 2 for suppliers via trigger (captures every change source)
CREATE TABLE IF NOT EXISTS core.supplier_history (
  history_id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  supplier_id        INT NOT NULL REFERENCES core.suppliers(supplier_id),
  name               TEXT NOT NULL,
  city               TEXT,
  payment_terms_days INT NOT NULL DEFAULT 15,
  is_active          BOOLEAN NOT NULL,
  valid_from         TIMESTAMPTZ NOT NULL,
  valid_to           TIMESTAMPTZ,
  CONSTRAINT chk_supplier_hist_range CHECK (valid_to IS NULL OR valid_to > valid_from),
  CONSTRAINT excl_supplier_hist_overlap EXCLUDE USING gist (
    supplier_id WITH =,
    tstzrange(valid_from, valid_to) WITH &&
  )
);

COMMENT ON TABLE core.supplier_history IS 'SCD Type 2 audit history of supplier name, city, payment terms, and active flag.';

-- Backfill existing suppliers BEFORE creating triggers (idempotent)
INSERT INTO core.supplier_history (supplier_id, name, city, payment_terms_days, is_active, valid_from)
SELECT s.supplier_id, s.name, s.city, s.payment_terms_days, s.is_active, s.created_at
FROM core.suppliers s
WHERE NOT EXISTS (
  SELECT 1 FROM core.supplier_history sh WHERE sh.supplier_id = s.supplier_id
);

CREATE OR REPLACE FUNCTION core.track_supplier_history()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
  v_ts TIMESTAMPTZ := clock_timestamp();  -- distinct per call even within one transaction
BEGIN
  IF TG_OP = 'UPDATE' THEN
    UPDATE core.supplier_history
    SET valid_to = v_ts
    WHERE supplier_id = NEW.supplier_id
      AND valid_to IS NULL;
  END IF;

  INSERT INTO core.supplier_history (
    supplier_id, name, city, payment_terms_days, is_active, valid_from
  )
  VALUES (
    NEW.supplier_id, NEW.name, NEW.city, NEW.payment_terms_days, NEW.is_active, v_ts
  );
  RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_sup_hist_ins ON core.suppliers;
CREATE TRIGGER trg_sup_hist_ins
  AFTER INSERT ON core.suppliers
  FOR EACH ROW
  EXECUTE FUNCTION core.track_supplier_history();

DROP TRIGGER IF EXISTS trg_sup_hist_upd ON core.suppliers;
CREATE TRIGGER trg_sup_hist_upd
  AFTER UPDATE ON core.suppliers
  FOR EACH ROW
  WHEN ((OLD.name, OLD.city, OLD.payment_terms_days, OLD.is_active)
        IS DISTINCT FROM (NEW.name, NEW.city, NEW.payment_terms_days, NEW.is_active))
  EXECUTE FUNCTION core.track_supplier_history();
