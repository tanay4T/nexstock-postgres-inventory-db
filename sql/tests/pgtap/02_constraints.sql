BEGIN;
SELECT plan(20);
SELECT tests.load_fixture();

-- Rule 2: Unique SKU & selling_price <= mrp
SELECT throws_ok(
  format($$INSERT INTO core.products (sku, name, brand_id, category_id)
           VALUES ('TEST-MILK', 'Duplicate SKU', %s, %s)$$,
         tests.fx('brand'), tests.fx('cat_nr')),
  '23505', NULL, 'rule 2: duplicate SKU is rejected'
);

SELECT throws_ok(
  format($$SELECT core.set_product_price(%s, 50.00, 55.00, clock_timestamp() + interval '1 second')$$,
         tests.fx('p_milk')),
  '23514', NULL, 'rule 2: selling_price > mrp is rejected'
);

-- Rule 4: expiry_date > mfg_date
SELECT throws_ok(
  format($$INSERT INTO core.batches (product_id, batch_code, mfg_date, expiry_date, unit_cost)
           VALUES (%s, 'BAD-EXP-1', CURRENT_DATE, CURRENT_DATE, 10.00)$$,
         tests.fx('p_milk')),
  '23514', NULL, 'rule 4: expiry_date equal to mfg_date is rejected'
);

SELECT throws_ok(
  format($$INSERT INTO core.batches (product_id, batch_code, mfg_date, expiry_date, unit_cost)
           VALUES (%s, 'BAD-EXP-2', CURRENT_DATE, CURRENT_DATE - 2, 10.00)$$,
         tests.fx('p_milk')),
  '23514', NULL, 'rule 4: expiry_date before mfg_date is rejected'
);

-- Rule 5: stock_levels non-negative & reserved <= quantity
SELECT throws_ok(
  format($$UPDATE core.stock_levels SET quantity = -1
           WHERE warehouse_id = %s AND product_id = %s AND batch_id = %s$$,
         tests.fx('wh_a'), tests.fx('p_milk'), tests.fx('b_soon')),
  '23514', NULL, 'rule 5: negative stock_levels.quantity is rejected'
);

SELECT throws_ok(
  format($$UPDATE core.stock_levels SET reserved_quantity = quantity + 1
           WHERE warehouse_id = %s AND product_id = %s AND batch_id = %s$$,
         tests.fx('wh_a'), tests.fx('p_milk'), tests.fx('b_soon')),
  '23514', NULL, 'reserved_quantity exceeding quantity is rejected'
);

-- Rule 7: movement_type enum & signed quantity constraints
SELECT throws_ok(
  $$SELECT 'NOT_A_TYPE'::core.movement_type$$,
  '22P02', NULL, 'rule 7: invalid movement_type enum is rejected'
);

SELECT throws_ok(
  format($$INSERT INTO core.stock_movements (warehouse_id, product_id, batch_id, movement_type, quantity, reference_type, moved_at)
           VALUES (%s, %s, %s, 'SALE', 3, 'TEST', now())$$,
         tests.fx('wh_a'), tests.fx('p_milk'), tests.fx('b_soon')),
  '23514', NULL, 'rule 7: SALE with positive quantity is rejected'
);

SELECT throws_ok(
  format($$INSERT INTO core.stock_movements (warehouse_id, product_id, batch_id, movement_type, quantity, reference_type, moved_at)
           VALUES (%s, %s, %s, 'PURCHASE_RECEIPT', -2, 'TEST', now())$$,
         tests.fx('wh_a'), tests.fx('p_milk'), tests.fx('b_soon')),
  '23514', NULL, 'rule 7: PURCHASE_RECEIPT with negative quantity is rejected'
);

SELECT throws_ok(
  format($$INSERT INTO core.stock_movements (warehouse_id, product_id, batch_id, movement_type, quantity, reference_type, moved_at)
           VALUES (%s, %s, %s, 'ADJUSTMENT', 0, 'TEST', now())$$,
         tests.fx('wh_a'), tests.fx('p_milk'), tests.fx('b_soon')),
  '23514', NULL, 'rule 7: ADJUSTMENT with zero quantity is rejected'
);

-- Domain & FK constraints
SELECT throws_ok(
  $$SELECT (-5.00)::core.money_inr$$,
  '23514', NULL, 'money_inr domain rejects negative amounts'
);

SELECT throws_ok(
  format($$INSERT INTO core.order_items (order_id, product_id, batch_id, quantity, unit_price, unit_mrp)
           VALUES (-1, %s, %s, 1, 10.00, 12.00)$$,
         tests.fx('p_milk'), tests.fx('b_soon')),
  '23503', NULL, 'order_items rejects missing order_id FK'
);

SELECT throws_ok(
  format($$INSERT INTO core.stock_movements (warehouse_id, product_id, batch_id, movement_type, quantity, reference_type, moved_at)
           VALUES (%s, %s, %s, 'PURCHASE_RECEIPT', 1, 'TEST', now())$$,
         tests.fx('wh_a'), tests.fx('p_chips'), tests.fx('b_soon')),
  '23503', NULL, 'composite FK blocks mismatched (batch_id, product_id) pair'
);

-- Rule 11: PO >5% over-receipt CHECK constraint
SELECT throws_ok(
  format($$WITH p AS (
             INSERT INTO core.purchase_orders (po_number, supplier_id, warehouse_id, created_by, status, expected_delivery_date)
             VALUES ('TEST-PO-CHK', %s, %s, %s, 'APPROVED', CURRENT_DATE + 1)
             RETURNING po_id
           )
           INSERT INTO core.purchase_order_items (po_id, product_id, ordered_qty, received_qty, unit_cost)
           SELECT po_id, %s, 100, 106, 20.00 FROM p$$,
         tests.fx('sup'), tests.fx('wh_a'), tests.fx('emp_a'), tests.fx('p_milk')),
  '23514', NULL, 'rule 11: received_qty > 105% of ordered_qty rejected'
);

-- Additional domain CHECK constraints
SELECT throws_ok(
  format($$INSERT INTO core.product_bundles (bundle_id, component_id, quantity)
           VALUES (%s, %s, 1)$$,
         tests.fx('p_milk'), tests.fx('p_milk')),
  '23514', NULL, 'bundle cannot contain itself'
);

SELECT throws_ok(
  format($$INSERT INTO core.stock_transfers (transfer_number, from_warehouse_id, to_warehouse_id, initiated_by)
           VALUES ('TEST-TRF-SELF', %s, %s, %s)$$,
         tests.fx('wh_a'), tests.fx('wh_a'), tests.fx('emp_a')),
  '23514', NULL, 'transfer cannot have identical source and destination warehouse'
);

SELECT throws_ok(
  format($$INSERT INTO core.orders (order_number, customer_id, address_id, warehouse_id, status, placed_at, delivered_at)
           VALUES ('TEST-ORD-TIME', %s, %s, %s, 'DELIVERED', now(), now() - interval '10 minutes')$$,
         tests.fx('cust'), tests.fx('addr'), tests.fx('wh_a')),
  '23514', NULL, 'delivered_at cannot precede placed_at'
);

SELECT throws_ok(
  format($$INSERT INTO core.purchase_orders (po_number, supplier_id, warehouse_id, created_by, status, expected_delivery_date)
           VALUES ('TEST-PO-STAT', %s, %s, %s, 'UNKNOWN', CURRENT_DATE + 1)$$,
         tests.fx('sup'), tests.fx('wh_a'), tests.fx('emp_a')),
  '23514', NULL, 'invalid PO status rejected by CHECK'
);

-- Positive controls (proves rejections above are real constraint hits, not broken fixtures)
SELECT lives_ok(
  format($$INSERT INTO core.stock_movements (warehouse_id, product_id, batch_id, movement_type, quantity, reference_type, moved_at)
           VALUES (%s, %s, %s, 'SALE', -1, 'TEST', now())$$,
         tests.fx('wh_a'), tests.fx('p_milk'), tests.fx('b_soon')),
  'control: valid negative SALE movement is accepted'
);

SELECT lives_ok(
  format($$INSERT INTO core.batches (product_id, batch_code, mfg_date, expiry_date, unit_cost)
           VALUES (%s, 'GOOD-BATCH-1', CURRENT_DATE - 1, CURRENT_DATE + 15, 20.00)$$,
         tests.fx('p_milk')),
  'control: valid batch with expiry > mfg is accepted'
);

SELECT * FROM finish();
ROLLBACK;
