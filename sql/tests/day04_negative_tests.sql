-- day04_negative_tests.sql
-- Verifies that every Day 4 business rule encoded as a constraint rejects invalid data.
-- Runs inside a transaction and rolls back at the end so it leaves no test artifacts.

BEGIN;

DO $$
DECLARE
  v_cat_id      INT;
  v_brand_id    INT;
  v_prod_id     INT;
  v_wh_id       INT;
  v_emp_id      INT;
  v_sup_id      INT;
  v_batch_id    INT;
  v_po_id       BIGINT;
BEGIN
  -- Setup valid parent fixtures
  INSERT INTO core.categories (name, is_leaf)
  VALUES ('__test_dairy', TRUE)
  RETURNING category_id INTO v_cat_id;

  INSERT INTO core.brands (name)
  VALUES ('__test_brand')
  RETURNING brand_id INTO v_brand_id;

  INSERT INTO core.products (sku, name, category_id, brand_id, unit_of_measure, mrp, selling_price)
  VALUES ('TEST-SKU-001', 'Test Milk 500ml', v_cat_id, v_brand_id, '500ml', 30.00, 28.00)
  RETURNING product_id INTO v_prod_id;

  INSERT INTO core.warehouses (warehouse_code, name, warehouse_type, city, locality)
  VALUES ('TEST-WH-01', 'Test Store', 'DARK_STORE', 'Mumbai', 'Bandra')
  RETURNING warehouse_id INTO v_wh_id;

  INSERT INTO core.employees (warehouse_id, full_name, role)
  VALUES (v_wh_id, 'Test Manager', 'STORE_MANAGER')
  RETURNING employee_id INTO v_emp_id;

  INSERT INTO core.suppliers (supplier_code, name, gstin)
  VALUES ('TEST-SUP-01', 'Test Supplier', '27AABCU9603R1ZM')
  RETURNING supplier_id INTO v_sup_id;

  INSERT INTO core.batches (product_id, batch_code, mfg_date, expiry_date, unit_cost)
  VALUES (v_prod_id, 'TEST-B01', DATE '2026-01-01', DATE '2026-01-10', 22.00)
  RETURNING batch_id INTO v_batch_id;

  INSERT INTO core.purchase_orders (po_number, supplier_id, warehouse_id, created_by, expected_delivery_date)
  VALUES ('TEST-PO-01', v_sup_id, v_wh_id, v_emp_id, DATE '2026-01-05')
  RETURNING po_id INTO v_po_id;

  -- Test 1: Negative stock_levels.quantity must fail
  BEGIN
    INSERT INTO core.stock_levels (warehouse_id, product_id, batch_id, quantity)
    VALUES (v_wh_id, v_prod_id, v_batch_id, -5);
    RAISE EXCEPTION 'FAIL: negative stock_levels.quantity was allowed';
  EXCEPTION WHEN check_violation THEN
    RAISE NOTICE 'PASS [1/10]: negative stock_levels.quantity rejected';
  END;

  -- Test 2: expiry_date <= mfg_date must fail
  BEGIN
    INSERT INTO core.batches (product_id, batch_code, mfg_date, expiry_date, unit_cost)
    VALUES (v_prod_id, 'TEST-B02', DATE '2026-02-10', DATE '2026-02-05', 22.00);
    RAISE EXCEPTION 'FAIL: expiry_date <= mfg_date was allowed';
  EXCEPTION WHEN check_violation THEN
    RAISE NOTICE 'PASS [2/10]: expiry_date <= mfg_date rejected';
  END;

  -- Test 3: selling_price > mrp must fail
  BEGIN
    INSERT INTO core.products (sku, name, category_id, brand_id, unit_of_measure, mrp, selling_price)
    VALUES ('TEST-SKU-002', 'Overpriced Milk', v_cat_id, v_brand_id, '500ml', 30.00, 35.00);
    RAISE EXCEPTION 'FAIL: selling_price > mrp was allowed';
  EXCEPTION WHEN check_violation THEN
    RAISE NOTICE 'PASS [3/10]: selling_price > mrp rejected';
  END;

  -- Test 4: Duplicate SKU must fail
  BEGIN
    INSERT INTO core.products (sku, name, category_id, brand_id, unit_of_measure, mrp, selling_price)
    VALUES ('TEST-SKU-001', 'Duplicate SKU', v_cat_id, v_brand_id, '500ml', 30.00, 25.00);
    RAISE EXCEPTION 'FAIL: duplicate SKU was allowed';
  EXCEPTION WHEN unique_violation THEN
    RAISE NOTICE 'PASS [4/10]: duplicate SKU rejected';
  END;

  -- Test 5: SALE with positive quantity must fail
  BEGIN
    INSERT INTO core.stock_movements (warehouse_id, product_id, batch_id, movement_type, quantity, moved_at)
    VALUES (v_wh_id, v_prod_id, v_batch_id, 'SALE', 3, TIMESTAMPTZ '2026-03-15 10:00:00+00');
    RAISE EXCEPTION 'FAIL: SALE with positive quantity was allowed';
  EXCEPTION WHEN check_violation THEN
    RAISE NOTICE 'PASS [5/10]: SALE with positive quantity rejected';
  END;

  -- Test 6: PURCHASE_RECEIPT with negative quantity must fail
  BEGIN
    INSERT INTO core.stock_movements (warehouse_id, product_id, batch_id, movement_type, quantity, moved_at)
    VALUES (v_wh_id, v_prod_id, v_batch_id, 'PURCHASE_RECEIPT', -10, TIMESTAMPTZ '2026-03-15 10:00:00+00');
    RAISE EXCEPTION 'FAIL: PURCHASE_RECEIPT with negative quantity was allowed';
  EXCEPTION WHEN check_violation THEN
    RAISE NOTICE 'PASS [6/10]: PURCHASE_RECEIPT with negative quantity rejected';
  END;

  -- Test 7: ADJUSTMENT with zero quantity must fail
  BEGIN
    INSERT INTO core.stock_movements (warehouse_id, product_id, batch_id, movement_type, quantity, moved_at)
    VALUES (v_wh_id, v_prod_id, v_batch_id, 'ADJUSTMENT', 0, TIMESTAMPTZ '2026-03-15 10:00:00+00');
    RAISE EXCEPTION 'FAIL: ADJUSTMENT with zero quantity was allowed';
  EXCEPTION WHEN check_violation THEN
    RAISE NOTICE 'PASS [7/10]: ADJUSTMENT with zero quantity rejected';
  END;

  -- Test 8: Negative money_inr domain must fail
  BEGIN
    INSERT INTO core.products (sku, name, category_id, brand_id, unit_of_measure, mrp, selling_price)
    VALUES ('TEST-SKU-003', 'Negative Price', v_cat_id, v_brand_id, '500ml', -10.00, 5.00);
    RAISE EXCEPTION 'FAIL: negative money_inr was allowed';
  EXCEPTION WHEN check_violation THEN
    RAISE NOTICE 'PASS [8/10]: negative money_inr domain rejected';
  END;

  -- Test 9: PO over-receipt > 5% tolerance must fail
  BEGIN
    INSERT INTO core.purchase_order_items (po_id, product_id, ordered_qty, received_qty, unit_cost)
    VALUES (v_po_id, v_prod_id, 100, 106, 20.00);
    RAISE EXCEPTION 'FAIL: received_qty > 105%% of ordered_qty was allowed';
  EXCEPTION WHEN check_violation THEN
    RAISE NOTICE 'PASS [9/10]: PO over-receipt > 5%% rejected';
  END;

  -- Test 10: Overlapping SCD Type 2 product_prices windows must fail
  INSERT INTO core.product_prices (product_id, selling_price, mrp, valid_from, valid_to, is_current)
  VALUES (v_prod_id, 28.00, 30.00, TIMESTAMPTZ '2026-01-01+00', TIMESTAMPTZ '2026-03-01+00', FALSE);

  BEGIN
    INSERT INTO core.product_prices (product_id, selling_price, mrp, valid_from, valid_to, is_current)
    VALUES (v_prod_id, 29.00, 30.00, TIMESTAMPTZ '2026-02-15+00', NULL, TRUE);
    RAISE EXCEPTION 'FAIL: overlapping product_prices validity window was allowed';
  EXCEPTION WHEN exclusion_violation THEN
    RAISE NOTICE 'PASS [10/10]: overlapping product_prices window rejected';
  END;
END $$;

ROLLBACK;
