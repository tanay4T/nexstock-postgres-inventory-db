-- e2e_flow.sql
-- Day 15 Master End-to-End Workflow Test:
-- PO -> approve -> partial receive (60) -> final receive (40) -> place_order (5) -> deliver -> return (2)
-- Asserts final stock_levels = 97, exact ledger reconciliation, and audit.change_log coverage.

BEGIN;

DO $$
DECLARE
  v_cat_id      INT;
  v_brand_id    INT;
  v_prod_id     INT;
  v_po_id       BIGINT;
  v_grn_1       BIGINT;
  v_grn_2       BIGINT;
  v_order_id    BIGINT;
  v_oi_id       BIGINT;
  v_return_id   BIGINT;
  v_po_status   TEXT;
  v_on_hand     BIGINT;
  v_ledger_sum  BIGINT;
  v_audit_cnt   INT;
BEGIN
  -- Fresh returnable test SKU in warehouse 2 (dark store)
  SELECT category_id INTO v_cat_id
  FROM core.categories
  WHERE is_leaf = TRUE AND is_returnable = TRUE AND return_window_days >= 5
  LIMIT 1;
  SELECT brand_id INTO v_brand_id FROM core.brands LIMIT 1;

  INSERT INTO core.products (sku, name, category_id, brand_id, unit_of_measure)
  VALUES ('NX-E2E-001', 'E2E Test Snacks Pack', v_cat_id, v_brand_id, '200g')
  RETURNING product_id INTO v_prod_id;

  INSERT INTO core.product_prices (product_id, selling_price, mrp, valid_from, valid_to, is_current)
  VALUES (v_prod_id, 95.00, 100.00, now() - INTERVAL '1 day', NULL, TRUE);

  -- 1. Create DRAFT PO for 100 units at warehouse 2, then approve
  v_po_id := core.create_purchase_order(
    1,
    2,
    jsonb_build_array(jsonb_build_object('product_id', v_prod_id, 'qty', 100, 'unit_cost', 70.00))
  );

  UPDATE core.purchase_orders SET status = 'APPROVED' WHERE po_id = v_po_id;

  -- 2. Partial receipt of 60 units -> status must become PARTIALLY_RECEIVED
  v_grn_1 := core.receive_goods(
    v_po_id,
    jsonb_build_array(jsonb_build_object(
      'product_id', v_prod_id,
      'qty', 60,
      'batch_code', 'E2E-B1',
      'mfg_date', CURRENT_DATE - 2,
      'expiry_date', CURRENT_DATE + 60
    ))
  );

  SELECT status INTO v_po_status FROM core.purchase_orders WHERE po_id = v_po_id;
  IF v_po_status <> 'PARTIALLY_RECEIVED' THEN
    RAISE EXCEPTION 'E2E failed: expected PARTIALLY_RECEIVED, got %', v_po_status;
  END IF;

  -- Receive remaining 40 units -> status must become RECEIVED
  v_grn_2 := core.receive_goods(
    v_po_id,
    jsonb_build_array(jsonb_build_object(
      'product_id', v_prod_id,
      'qty', 40,
      'batch_code', 'E2E-B2',
      'mfg_date', CURRENT_DATE - 1,
      'expiry_date', CURRENT_DATE + 90
    ))
  );

  SELECT status INTO v_po_status FROM core.purchase_orders WHERE po_id = v_po_id;
  IF v_po_status <> 'RECEIVED' THEN
    RAISE EXCEPTION 'E2E failed: expected RECEIVED, got %', v_po_status;
  END IF;

  -- 3. Place an order for 5 units (FEFO picks E2E-B1 first) and complete delivery
  v_order_id := core.place_order(
    1,
    2,
    jsonb_build_array(jsonb_build_object('product_id', v_prod_id, 'qty', 5))
  );

  SELECT order_item_id INTO v_oi_id
  FROM core.order_items
  WHERE order_id = v_order_id AND product_id = v_prod_id;

  UPDATE core.orders SET status = 'PACKED'           WHERE order_id = v_order_id;
  UPDATE core.orders SET status = 'OUT_FOR_DELIVERY' WHERE order_id = v_order_id;
  UPDATE core.orders SET status = 'DELIVERED', delivered_at = now() WHERE order_id = v_order_id;

  -- 4. Return 2 units
  v_return_id := core.process_return(v_oi_id, 2, 'Damaged box');

  -- 5. Assert stock_levels = 100 - 5 + 2 = 97
  v_on_hand := core.fn_stock_on_hand(2, v_prod_id);
  IF v_on_hand <> 97 THEN
    RAISE EXCEPTION 'E2E failed: expected stock_on_hand = 97, got %', v_on_hand;
  END IF;

  -- 6. Assert ledger SUM = stock_levels for the product
  SELECT COALESCE(SUM(quantity), 0)::BIGINT INTO v_ledger_sum
  FROM core.stock_movements
  WHERE warehouse_id = 2 AND product_id = v_prod_id;

  IF v_ledger_sum <> v_on_hand THEN
    RAISE EXCEPTION 'E2E failed: ledger sum (%) <> stock_on_hand (%)', v_ledger_sum, v_on_hand;
  END IF;

  -- 7. Assert audit.change_log recorded PO transitions (INSERT + APPROVED + PARTIALLY_RECEIVED + RECEIVED = 4)
  SELECT COUNT(*) INTO v_audit_cnt
  FROM audit.change_log
  WHERE table_name = 'core.purchase_orders'
    AND (new_data->>'po_id')::BIGINT = v_po_id;

  IF v_audit_cnt < 4 THEN
    RAISE EXCEPTION 'E2E failed: expected >= 4 PO audit rows, got %', v_audit_cnt;
  END IF;

  RAISE NOTICE 'E2E PASSED: PO % -> GRNs (%, %) -> Order % -> Return % -> stock=97, ledger=97, audit_rows=%',
    v_po_id, v_grn_1, v_grn_2, v_order_id, v_return_id, v_audit_cnt;
END $$;

ROLLBACK;
