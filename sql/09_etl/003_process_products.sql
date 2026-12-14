-- 003_process_products.sql
-- Day 21 + Day 22: Clean, validate, dedupe, reject, idempotently upsert products,
-- apply SCD Type 2 price updates, and reconcile 100% of input rows.

CREATE OR REPLACE PROCEDURE staging.process_products(p_run_id BIGINT, p_rows_read INT)
LANGUAGE plpgsql
AS $$
DECLARE
  v_valid INT;
  v_ins   INT;
  v_upd   INT;
  v_rej   INT;
BEGIN
  -- 1. CLEAN: trim, normalize case, resolve lookups, safe-cast numbers
  INSERT INTO staging.products_clean (
    run_id, row_num, sku, name, brand_id, category_id, mrp, selling_price, reorder_level, reject_reason
  )
  SELECT
    r.run_id,
    r.row_num,
    upper(nullif(btrim(r.sku), '')),
    initcap(nullif(regexp_replace(btrim(r.name), '\s+', ' ', 'g'), '')),
    b.brand_id,
    cp.category_id,
    staging.try_numeric(r.mrp),
    staging.try_numeric(r.selling_price),
    CASE WHEN btrim(r.reorder_level) ~ '^\d+$' THEN btrim(r.reorder_level)::int END,
    NULL
  FROM staging.products_raw r
  LEFT JOIN core.brands b
    ON lower(b.name) = lower(btrim(r.brand))
  LEFT JOIN core.v_category_paths cp
    ON lower(cp.path) = lower(btrim(r.category_path))
  WHERE r.run_id = p_run_id;

  -- 2. VALIDATE: collect all rejection reasons per row
  UPDATE staging.products_clean
  SET reject_reason = nullif(concat_ws('; ',
    CASE WHEN sku IS NULL THEN 'missing sku' END,
    CASE WHEN name IS NULL THEN 'missing name' END,
    CASE WHEN mrp IS NULL OR mrp <= 0 THEN 'invalid mrp' END,
    CASE WHEN selling_price IS NULL OR selling_price <= 0 THEN 'invalid selling price' END,
    CASE WHEN selling_price > mrp THEN 'selling price above mrp' END,
    CASE WHEN category_id IS NULL THEN 'unknown or non-leaf category' END,
    CASE WHEN brand_id IS NULL THEN 'unknown brand' END
  ), '')
  WHERE run_id = p_run_id;

  -- 3. DEDUPE within file: latest valid row per SKU wins
  UPDATE staging.products_clean p
  SET reject_reason = 'duplicate sku in file (superseded by a later row)'
  WHERE p.run_id = p_run_id
    AND p.reject_reason IS NULL
    AND EXISTS (
      SELECT 1
      FROM staging.products_clean q
      WHERE q.run_id = p.run_id
        AND q.sku    = p.sku
        AND q.reject_reason IS NULL
        AND q.row_num > p.row_num
    );

  -- 4. REJECTS: archive raw JSON payload + reasons
  INSERT INTO audit.rejected_rows (run_id, source_table, source_row_num, reason, raw_data)
  SELECT c.run_id, 'products', c.row_num, c.reject_reason, to_jsonb(r)
  FROM staging.products_clean c
  INNER JOIN staging.products_raw r USING (run_id, row_num)
  WHERE c.run_id = p_run_id
    AND c.reject_reason IS NOT NULL;

  -- 5. IDEMPOTENT UPSERT into core.products (skips unchanged rows)
  WITH up AS (
    INSERT INTO core.products AS p (sku, name, brand_id, category_id, reorder_level)
    SELECT
      sku,
      name,
      brand_id,
      category_id,
      COALESCE(reorder_level, 20)
    FROM staging.products_clean
    WHERE run_id = p_run_id
      AND reject_reason IS NULL
    ON CONFLICT (sku) DO UPDATE
      SET name          = EXCLUDED.name,
          brand_id      = EXCLUDED.brand_id,
          category_id   = EXCLUDED.category_id,
          reorder_level = EXCLUDED.reorder_level
      WHERE (p.name, p.brand_id, p.category_id, p.reorder_level)
            IS DISTINCT FROM (EXCLUDED.name, EXCLUDED.brand_id, EXCLUDED.category_id, EXCLUDED.reorder_level)
    RETURNING (xmax = 0) AS inserted
  )
  SELECT
    COUNT(*) FILTER (WHERE inserted),
    COUNT(*) FILTER (WHERE NOT inserted)
  INTO v_ins, v_upd
  FROM up;

  -- 5b. Sync SCD Type 2 prices via set_product_price (idempotent: skips unchanged prices)
  PERFORM core.set_product_price(pr.product_id, c.mrp, c.selling_price)
  FROM staging.products_clean c
  INNER JOIN core.products pr ON pr.sku = c.sku
  WHERE c.run_id = p_run_id
    AND c.reject_reason IS NULL;

  SELECT COUNT(*) INTO v_valid
  FROM staging.products_clean
  WHERE run_id = p_run_id AND reject_reason IS NULL;

  SELECT COUNT(*) INTO v_rej
  FROM audit.rejected_rows
  WHERE run_id = p_run_id;

  -- 6. RECONCILE: every input row must be accounted for exactly once
  IF v_ins + v_upd + (v_valid - v_ins - v_upd) + v_rej <> p_rows_read THEN
    RAISE EXCEPTION 'Row count mismatch: read %, accounted %', p_rows_read, v_valid + v_rej;
  END IF;

  UPDATE audit.etl_run_log
  SET status         = 'SUCCESS',
      finished_at    = now(),
      rows_read      = p_rows_read,
      rows_inserted  = v_ins,
      rows_updated   = v_upd,
      rows_unchanged = v_valid - v_ins - v_upd,
      rows_rejected  = v_rej
  WHERE run_id = p_run_id;
END;
$$;

COMMENT ON PROCEDURE staging.process_products(BIGINT, INT) IS 'Idempotent staging-to-core product ETL with multi-reason validation, dedupe, SCD2 pricing, and row reconciliation.';
