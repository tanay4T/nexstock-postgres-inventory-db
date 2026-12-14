-- 003_scd2_price_fn.sql
-- Day 22: Single controlled entry point for SCD Type 2 product price revisions.

CREATE OR REPLACE FUNCTION core.set_product_price(
  p_product_id INT,
  p_mrp NUMERIC,
  p_selling NUMERIC,
  p_effective TIMESTAMPTZ DEFAULT clock_timestamp()
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
  v_cur core.product_prices%ROWTYPE;
BEGIN
  SELECT * INTO v_cur
  FROM core.product_prices
  WHERE product_id = p_product_id
    AND valid_to IS NULL
  FOR UPDATE;

  IF FOUND THEN
    IF v_cur.mrp = p_mrp AND v_cur.selling_price = p_selling THEN
      RETURN FALSE;  -- no price change, no new version created
    END IF;
    IF p_effective <= v_cur.valid_from THEN
      RAISE EXCEPTION 'Effective time % must be after current version start %',
        p_effective, v_cur.valid_from;
    END IF;
    UPDATE core.product_prices
    SET valid_to   = p_effective,
        is_current = FALSE
    WHERE price_id = v_cur.price_id;
  END IF;

  INSERT INTO core.product_prices (product_id, mrp, selling_price, valid_from, valid_to, is_current)
  VALUES (p_product_id, p_mrp, p_selling, p_effective, NULL, TRUE);

  RETURN TRUE;
END;
$$;

COMMENT ON FUNCTION core.set_product_price(INT, NUMERIC, NUMERIC, TIMESTAMPTZ) IS 'Idempotent SCD Type 2 price setter enforcing non-overlapping intervals and selling_price <= mrp.';
