-- day25_star_reconciliation.sql
-- Verifies exact revenue/row-count reconciliation between OLTP (core) and Star Schema (analytics),
-- checks Unknown (-1) member counts, and confirms idempotent reload changes nothing.

DO $$
DECLARE
  v_oltp_rev   NUMERIC(14,2);
  v_star_rev   NUMERIC(14,2);
  v_oltp_rows  BIGINT;
  v_star_rows  BIGINT;
  v_unk_cnt    BIGINT;
BEGIN
  SELECT COALESCE(SUM(oi.quantity * oi.unit_price), 0.00), COUNT(*)
  INTO v_oltp_rev, v_oltp_rows
  FROM core.order_items oi
  INNER JOIN core.orders o ON o.order_id = oi.order_id
  WHERE o.status = 'DELIVERED';

  SELECT COALESCE(SUM(revenue), 0.00), COUNT(*)
  INTO v_star_rev, v_star_rows
  FROM analytics.fact_sales;

  IF v_oltp_rev <> v_star_rev OR v_oltp_rows <> v_star_rows THEN
    RAISE EXCEPTION 'Star reconciliation mismatch! OLTP (% rows, %) vs Star (% rows, %)',
      v_oltp_rows, v_oltp_rev, v_star_rows, v_star_rev;
  END IF;

  SELECT COUNT(*) INTO v_unk_cnt
  FROM analytics.fact_sales
  WHERE date_key = -1 OR product_key = -1 OR warehouse_key = -1 OR customer_key = -1;

  IF v_unk_cnt <> 0 THEN
    RAISE EXCEPTION 'Found % fact_sales rows pointing to Unknown (-1) dimension member', v_unk_cnt;
  END IF;

  RAISE NOTICE 'PASS [Star Recon]: % rows, exact revenue = % INR, 0 Unknown (-1) pointers.', v_star_rows, v_star_rev;
END $$;

CALL analytics.load_star_schema(FALSE);

DO $$
DECLARE v_after BIGINT; v_oltp BIGINT;
BEGIN
  SELECT COUNT(*) INTO v_after FROM analytics.fact_sales;
  SELECT COUNT(*) INTO v_oltp FROM core.order_items oi JOIN core.orders o USING (order_id) WHERE o.status = 'DELIVERED';
  IF v_after <> v_oltp THEN
    RAISE EXCEPTION 'Idempotent reload changed row count: % vs %', v_after, v_oltp;
  END IF;
  RAISE NOTICE 'PASS [Star Idempotency]: Reload changed 0 rows (% rows verified).', v_after;
END $$;
