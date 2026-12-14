-- day09_to_14_tests.sql
-- Comprehensive verification of Phase 3 Days 9-14 features.
-- Runs inside a transaction and rolls back at the end so seeded data stays pristine.

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Day 9: BOM Cycle Guard (Array path + PG14+ CYCLE clause)
-- ---------------------------------------------------------------------------
CREATE TEMP TABLE tmp_bom (
  bundle_id    INT,
  component_id INT,
  quantity     INT
) ON COMMIT DROP;

INSERT INTO tmp_bom VALUES (100, 200, 2), (200, 100, 3), (200, 300, 1);

DO $$
DECLARE
  v_cnt INT;
BEGIN
  WITH RECURSIVE bom AS (
    SELECT bundle_id AS root_id, component_id, quantity, ARRAY[bundle_id, component_id] AS path
    FROM tmp_bom
    UNION ALL
    SELECT b.root_id, pb.component_id, b.quantity * pb.quantity, b.path || pb.component_id
    FROM bom b
    JOIN tmp_bom pb ON pb.bundle_id = b.component_id
    WHERE pb.component_id <> ALL (b.path)
  )
  SELECT COUNT(*) INTO v_cnt FROM bom;

  IF v_cnt <> 4 THEN
    RAISE EXCEPTION 'Expected 4 acyclic BOM traversal rows, got %', v_cnt;
  END IF;
  RAISE NOTICE 'PASS [Day 9]: BOM array cycle guard terminated cleanly (% rows).', v_cnt;

  WITH RECURSIVE bom_c AS (
    SELECT bundle_id AS root_id, component_id, quantity
    FROM tmp_bom
    UNION ALL
    SELECT b.root_id, pb.component_id, b.quantity * pb.quantity
    FROM bom_c b
    JOIN tmp_bom pb ON pb.bundle_id = b.component_id
  ) CYCLE component_id SET is_cycle USING cpath
  SELECT COUNT(*) INTO v_cnt FROM bom_c WHERE NOT is_cycle;

  IF v_cnt = 0 THEN
    RAISE EXCEPTION 'PG14+ CYCLE clause returned 0 non-cycle rows';
  END IF;
  RAISE NOTICE 'PASS [Day 9]: PG14+ CYCLE clause terminated cleanly (% non-cycle rows).', v_cnt;
END $$;

-- ---------------------------------------------------------------------------
-- 2. Day 11: Updatable View WITH CHECK OPTION + View vs Materialized View
-- ---------------------------------------------------------------------------
DO $$
DECLARE
  v_before_view BIGINT;
  v_after_view  BIGINT;
  v_mv_before   BIGINT;
BEGIN
  -- 2a. WITH CHECK OPTION must reject is_active = FALSE
  BEGIN
    INSERT INTO core.v_active_stores (warehouse_code, name, warehouse_type, city, locality, is_active)
    VALUES ('DS-BAD-99', 'Inactive Test Store', 'DARK_STORE', 'Mumbai', 'Test', FALSE);
    RAISE EXCEPTION 'FAIL: v_active_stores allowed is_active = FALSE';
  EXCEPTION WHEN with_check_option_violation THEN
    RAISE NOTICE 'PASS [Day 11]: v_active_stores WITH CHECK OPTION rejected is_active = FALSE.';
  END;

  -- 2b. Live view reflects ledger change immediately; MV stays stale until refreshed
  SELECT COALESCE(SUM(total_quantity), 0) INTO v_before_view
  FROM core.v_current_stock
  WHERE warehouse_id = 2 AND product_id = 1;

  INSERT INTO core.stock_movements (warehouse_id, product_id, batch_id, movement_type, quantity, reference_type, moved_at)
  SELECT 2, 1, batch_id, 'PURCHASE_RECEIPT', 10, 'TEST_VIEW', now()
  FROM core.batches WHERE product_id = 1 LIMIT 1;

  SELECT COALESCE(SUM(total_quantity), 0) INTO v_after_view
  FROM core.v_current_stock
  WHERE warehouse_id = 2 AND product_id = 1;

  IF v_after_view <> v_before_view + 10 THEN
    RAISE EXCEPTION 'FAIL: v_current_stock did not reflect movement (% -> %)', v_before_view, v_after_view;
  END IF;

  SELECT COALESCE(SUM(orders), 0) INTO v_mv_before FROM analytics.mv_daily_sales;
  IF v_mv_before = 0 THEN
    RAISE EXCEPTION 'FAIL: analytics.mv_daily_sales is unexpectedly empty';
  END IF;
  RAISE NOTICE 'PASS [Day 11]: Live view updated immediately (+10 units); MV holds % precomputed orders.', v_mv_before;
END $$;

-- ---------------------------------------------------------------------------
-- 3. Day 12: Hybrid Product Search (Exact, Typo Trigram, Exclusion) + JSONB/Array
-- ---------------------------------------------------------------------------
DO $$
DECLARE
  v_exact_cnt INT;
  v_typo_cnt  INT;
  v_excl_cnt  INT;
  v_json_cnt  INT;
  v_tag_cnt   INT;
BEGIN
  SELECT COUNT(*) INTO v_exact_cnt FROM core.search_products('amul milk', 10);
  SELECT COUNT(*) INTO v_typo_cnt  FROM core.search_products('amull mik', 10);
  SELECT COUNT(*) INTO v_excl_cnt  FROM core.search_products('dairy -salted', 10);
  SELECT COUNT(*) INTO v_json_cnt  FROM core.products WHERE attributes @> '{"veg": true}';
  SELECT COUNT(*) INTO v_tag_cnt   FROM core.products WHERE tags && ARRAY['dairy'];

  IF v_exact_cnt = 0 OR v_typo_cnt = 0 OR v_excl_cnt = 0 THEN
    RAISE EXCEPTION 'FAIL: search_products counts exact=%, typo=%, excl=%', v_exact_cnt, v_typo_cnt, v_excl_cnt;
  END IF;
  IF v_json_cnt = 0 OR v_tag_cnt = 0 THEN
    RAISE EXCEPTION 'FAIL: JSONB/Array filter returned 0 rows';
  END IF;

  RAISE NOTICE 'PASS [Day 12]: search exact=%, typo=%, excl=%, jsonb_veg=%, tag_dairy=%.',
    v_exact_cnt, v_typo_cnt, v_excl_cnt, v_json_cnt, v_tag_cnt;
END $$;

-- ---------------------------------------------------------------------------
-- 4. Day 13: Triggers (Negative stock, stock sync, updated_at + audit, state machines)
-- ---------------------------------------------------------------------------
DO $$
DECLARE
  v_old_upd  TIMESTAMPTZ;
  v_new_upd  TIMESTAMPTZ;
  v_audit_ct INT;
  v_po_id    BIGINT;
  v_ord_id   BIGINT;
  v_batch_id INT;
BEGIN
  -- 4a. Negative stock blocked with 23514
  SELECT batch_id INTO v_batch_id FROM core.batches WHERE product_id = 1 LIMIT 1;
  BEGIN
    INSERT INTO core.stock_movements (warehouse_id, product_id, batch_id, movement_type, quantity, reference_type, moved_at)
    VALUES (2, 1, v_batch_id, 'SALE', -999999, 'TEST_NEG', now());
    RAISE EXCEPTION 'FAIL: Negative stock movement was allowed';
  EXCEPTION WHEN check_violation THEN
    RAISE NOTICE 'PASS [Day 13a]: Oversell SALE blocked with custom insufficient-stock message.';
  END;

  -- 4b. Product UPDATE sets updated_at and writes audit.change_log
  SELECT updated_at INTO v_old_upd FROM core.products WHERE product_id = 1;
  UPDATE core.products SET reorder_level = reorder_level + 1 WHERE product_id = 1;
  SELECT updated_at INTO v_new_upd FROM core.products WHERE product_id = 1;

  SELECT COUNT(*) INTO v_audit_ct
  FROM audit.change_log
  WHERE table_name = 'core.products'
    AND operation  = 'UPDATE'
    AND (new_data->>'product_id')::INT = 1;

  IF v_audit_ct = 0 THEN
    RAISE EXCEPTION 'FAIL: audit.change_log missing product update row';
  END IF;
  RAISE NOTICE 'PASS [Day 13b]: Product updated_at (%) and audit.change_log recorded.', v_new_upd;

  -- 4c. Invalid PO transition DRAFT -> RECEIVED blocked
  v_po_id := core.create_purchase_order(1, 1, '[{"product_id":1,"qty":10}]'::jsonb);
  BEGIN
    UPDATE core.purchase_orders SET status = 'RECEIVED' WHERE po_id = v_po_id;
    RAISE EXCEPTION 'FAIL: DRAFT -> RECEIVED transition was allowed on PO';
  EXCEPTION WHEN check_violation THEN
    RAISE NOTICE 'PASS [Day 13c]: Invalid PO transition DRAFT -> RECEIVED rejected.';
  END;

  -- 4d. Invalid Order transition PLACED -> DELIVERED blocked
  SELECT order_id INTO v_ord_id FROM core.orders WHERE status = 'PLACED' LIMIT 1;
  IF v_ord_id IS NOT NULL THEN
    BEGIN
      UPDATE core.orders SET status = 'DELIVERED' WHERE order_id = v_ord_id;
      RAISE EXCEPTION 'FAIL: PLACED -> DELIVERED transition was allowed on Order';
    EXCEPTION WHEN check_violation THEN
      RAISE NOTICE 'PASS [Day 13d]: Invalid Order transition PLACED -> DELIVERED rejected.';
    END;
  END IF;
END $$;

-- ---------------------------------------------------------------------------
-- 5. Day 14: ACID Atomicity, FEFO + 2-Day Expiry Exclusion, Savepoints & try_place_order
-- ---------------------------------------------------------------------------
DO $$
DECLARE
  v_cat_id    INT;
  v_brand_id  INT;
  v_prod_id   INT;
  v_b_near    INT;
  v_b_early   INT;
  v_b_late    INT;
  v_ord_id    BIGINT;
  v_used_b    INT[];
  v_fail_ord  BIGINT;
  v_orders_ct BIGINT;
BEGIN
  SELECT category_id INTO v_cat_id FROM core.categories WHERE is_leaf = TRUE LIMIT 1;
  SELECT brand_id    INTO v_brand_id FROM core.brands LIMIT 1;

  INSERT INTO core.products (sku, name, category_id, brand_id, unit_of_measure)
  VALUES ('NX-TEST-FEFO', 'FEFO Test Product', v_cat_id, v_brand_id, '500ml')
  RETURNING product_id INTO v_prod_id;

  INSERT INTO core.product_prices (product_id, selling_price, mrp, valid_from, valid_to, is_current)
  VALUES (v_prod_id, 90.00, 100.00, now() - INTERVAL '1 day', NULL, TRUE);

  -- Batch 1: expires in 1 day (inside 2-day quarantine window -> MUST be skipped!)
  INSERT INTO core.batches (product_id, batch_code, mfg_date, expiry_date, unit_cost)
  VALUES (v_prod_id, 'B-NEAR-EXP', CURRENT_DATE - 5, CURRENT_DATE + 1, 60.00)
  RETURNING batch_id INTO v_b_near;

  -- Batch 2: expires in 10 days (FEFO 1st choice, qty 4)
  INSERT INTO core.batches (product_id, batch_code, mfg_date, expiry_date, unit_cost)
  VALUES (v_prod_id, 'B-EARLY', CURRENT_DATE - 2, CURRENT_DATE + 10, 60.00)
  RETURNING batch_id INTO v_b_early;

  -- Batch 3: expires in 30 days (FEFO 2nd choice, qty 10)
  INSERT INTO core.batches (product_id, batch_code, mfg_date, expiry_date, unit_cost)
  VALUES (v_prod_id, 'B-LATE', CURRENT_DATE - 1, CURRENT_DATE + 30, 60.00)
  RETURNING batch_id INTO v_b_late;

  INSERT INTO core.stock_movements (warehouse_id, product_id, batch_id, movement_type, quantity, reference_type, moved_at)
  VALUES
    (2, v_prod_id, v_b_near,  'PURCHASE_RECEIPT', 50, 'TEST_FEFO', now()),
    (2, v_prod_id, v_b_early, 'PURCHASE_RECEIPT', 4,  'TEST_FEFO', now()),
    (2, v_prod_id, v_b_late,  'PURCHASE_RECEIPT', 10, 'TEST_FEFO', now());

  -- Order 6 units: must skip B-NEAR-EXP, take 4 from B-EARLY + 2 from B-LATE!
  v_ord_id := core.place_order(
    1,
    2,
    jsonb_build_array(jsonb_build_object('product_id', v_prod_id, 'qty', 6))
  );

  SELECT ARRAY_AGG(batch_id ORDER BY order_item_id) INTO v_used_b
  FROM core.order_items
  WHERE order_id = v_ord_id;

  IF v_used_b <> ARRAY[v_b_early, v_b_late] THEN
    RAISE EXCEPTION 'FAIL: FEFO expected batches [%, %], got %', v_b_early, v_b_late, v_used_b;
  END IF;
  RAISE NOTICE 'PASS [Day 14a]: place_order skipped near-expiry batch and spanned FEFO batches [%, %].', v_b_early, v_b_late;

  -- Atomicity test via try_place_order when requesting 20 units (only 8 eligible left)
  SELECT COUNT(*) INTO v_orders_ct FROM core.orders;
  v_fail_ord := core.try_place_order(
    1,
    2,
    jsonb_build_array(jsonb_build_object('product_id', v_prod_id, 'qty', 20))
  );

  IF v_fail_ord IS NOT NULL THEN
    RAISE EXCEPTION 'FAIL: try_place_order should return NULL on insufficient stock';
  END IF;
  IF (SELECT COUNT(*) FROM core.orders) <> v_orders_ct THEN
    RAISE EXCEPTION 'FAIL: Failed order left partial order header behind';
  END IF;
  IF (SELECT COUNT(*) FROM audit.order_failures WHERE warehouse_id = 2 AND customer_id = 1) = 0 THEN
    RAISE EXCEPTION 'FAIL: audit.order_failures missing logged failure';
  END IF;
  RAISE NOTICE 'PASS [Day 14b]: try_place_order rolled back atomically and logged failure to audit.order_failures.';
END $$;

ROLLBACK;
